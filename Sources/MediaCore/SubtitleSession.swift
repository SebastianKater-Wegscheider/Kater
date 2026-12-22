import Foundation
#if KATER_IOS15
import Combine
#else
import Observation
#endif

/// One subtitle session per open player ticket. The saved item belongs to
/// a profile, source, film and version. Online selections never become codec
/// stream indices or get included in server track preferences.
#if !KATER_IOS15
@Observable
#endif
@MainActor
public final class SubtitleSession {
    private let edition: SubtitleEdition
    private let vault: Vault
    private let client: OpenSubtitles?
    private let fingerprint: @Sendable () async throws -> String
    private let change: @MainActor (Bool) -> Void
    public let persistent: Bool
    public let direct: Bool
    private var closed = false
    private var runID = UUID()
    #if KATER_IOS15
    @Published
    #endif
    private var work: Task<Void, Never>?
    private var writes: Task<Void, Never>?
    #if KATER_IOS15
    @Published
    #endif
    private var access: SubtitleAccess?
    private var hash: String?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var results: [SubtitleOption] = []
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var preview: SubtitleDownload?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var saved: SubtitleDownload?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var active: Captions?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var removed = false
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var remaining: Int?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var message: String?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var settingsRevision = 0
    public var working: Bool { work != nil }
    public var language: String { access?.language ?? "en" }
    public var configured: Bool { access != nil }
    public var signedIn: Bool { access?.signedIn == true }
    public var automatic: Bool { access?.automatic[edition.owner] != nil }
    public var delay: Int { saved?.delay ?? 0 }

    public convenience init?(ticket: Ticket, vault: Vault, persistent: Bool, change: @escaping @MainActor (Bool) -> Void) {
        guard let edition = SubtitleEdition(ticket: ticket) else { return nil }
        self.init(edition: edition, vault: vault, persistent: persistent, direct: ticket.direct, client: nil,
                  fingerprint: { try await SubtitleEdition.fingerprint(for: ticket) }, change: change)
    }

    init(edition: SubtitleEdition, vault: Vault, persistent: Bool, direct: Bool, client: OpenSubtitles?,
         fingerprint: @escaping @Sendable () async throws -> String, change: @escaping @MainActor (Bool) -> Void) {
        self.edition = edition
        self.vault = vault
        self.persistent = persistent
        self.direct = direct
        self.client = client
        self.fingerprint = fingerprint
        self.change = change
    }

    public func begin(hasSelectedTrack: Bool) {
        perform {
            // Until Kater has a registered client, ignore even a previously enabled
            // automatic lookup. Only provider fixtures inject a client.
            let credentials = self.client == nil ? nil : try await self.vault.subtitleAccess()
            try Task.checkCancellation()
            self.access = credentials
            if self.direct, self.persistent, let language = credentials?.automatic[self.edition.owner] {
                self.access?.language = language
            }
            guard self.persistent else { return }
            let stored = try await self.vault.subtitle(self.edition)
            try Task.checkCancellation()
            self.saved = stored?.track
            self.removed = stored?.removed == true
            guard !hasSelectedTrack, !self.removed, self.direct else { return }
            if let saved = self.saved {
                guard saved.enabled, let expected = saved.option.fingerprint else { return }
                guard try await self.readHash() == expected else { throw SubtitleIssue.edition }
                try Task.checkCancellation()
                self.activate(saved, persist: false)
                return
            }
            guard let client = self.client, let access = self.access, self.automatic else { return }
            let hash = try await self.readHash()
            let matches = try await client.search(access, hash: hash, title: "", automatic: true)
            try Task.checkCancellation()
            self.results = matches
            guard let option = OpenSubtitles.automatic(matches, language: access.language, hash: hash) else {
                if !matches.isEmpty { self.message = "Choose a release manually. No download was made." }
                return
            }
            // The account may have been unlinked during the search.
            guard try await self.vault.subtitleAccess() == credentials else { return }
            let (file, remaining) = try await client.download(option, using: access)
            guard try await self.readHash() == hash, try await self.vault.subtitleAccess() == credentials else {
                throw SubtitleIssue.edition
            }
            try Task.checkCancellation()
            self.remaining = remaining
            self.activate(file)
        }
    }

    private func readHash() async throws -> String {
        do {
            let value = try await fingerprint()
            try Task.checkCancellation()
            hash = value
            return value
        } catch {
            try Task.checkCancellation()
            throw SubtitleIssue.edition
        }
    }

    func configure(key: String, username: String, password: String, language: String, automatic: Bool) {
        guard let client else { return }
        perform {
            var next: SubtitleAccess
            let code = try SubtitleAccess.code(language)
            if key.isEmpty, let current = self.access {
                next = current
                next.language = code
            } else {
                next = try SubtitleAccess(key: key.trimmingCharacters(in: .whitespacesAndNewlines), language: code)
            }
            if !username.isEmpty || !password.isEmpty {
                next = try await client.login(next, username: username, password: password)
            }
            try Task.checkCancellation()
            if self.persistent && self.direct {
                next.automatic[self.edition.owner] = automatic ? code : nil
            }
            try await self.vault.saveSubtitleAccess(next)
            try Task.checkCancellation()
            self.access = next
            self.preview = nil
            self.results = []
            self.remaining = nil
            self.settingsRevision += 1
            self.message = "Settings saved to this profile."
        }
    }

    public func unlink() {
        perform {
            let previous = self.access
            try await self.vault.saveSubtitleAccess(nil)
            self.access = nil
            self.results = []
            self.preview = nil
            self.remaining = nil
            if let previous, let client = self.client { try? await client.logout(previous) }
        }
    }

    func search(title: String) {
        guard let client else { return }
        perform {
            guard let access = self.access else { throw SubtitleIssue.credentials }
            self.results = []
            self.preview = nil
            self.hash = nil
            if self.direct { _ = try? await self.readHash() }
            try Task.checkCancellation()
            let matches = try await client.search(access, hash: self.hash, title: title, automatic: false)
            try Task.checkCancellation()
            guard !matches.isEmpty else { throw SubtitleIssue.empty }
            self.results = matches
        }
    }

    func preview(_ option: SubtitleOption) {
        guard let client, results.contains(option), let access else { return }
        if let saved, option.id == saved.option.id, option.fingerprint == saved.option.fingerprint {
            preview = saved
            return
        }
        if preview?.option == option { return }
        perform {
            self.preview = nil
            guard self.remaining != 0 else { throw SubtitleIssue.quota }
            let (file, remaining) = try await client.download(option, using: access)
            try Task.checkCancellation()
            self.remaining = remaining
            self.preview = file
        }
    }

    public func dismissPreview() { preview = nil }

    public func applyPreview() {
        guard let preview, preview.option.fingerprint == hash else { return }
        use(preview)
    }

    public func enableSaved() {
        if let saved { use(saved) }
    }

    private func use(_ file: SubtitleDownload) {
        perform {
            if let expected = file.option.fingerprint, try await self.readHash() != expected { throw SubtitleIssue.edition }
            try Task.checkCancellation()
            self.activate(file)
        }
    }

    private func activate(_ file: SubtitleDownload, persist: Bool = true) {
        guard !closed else { return }
        let captions = Captions(vtt: file.text)
        guard !captions.isEmpty else { return }
        saved = file
        saved?.enabled = true
        active = captions
        preview = nil
        removed = false
        change(true)
        if persist { store() }
    }

    public func useBuiltIn() {
        cancel()
        guard active != nil else { return }
        saved?.enabled = false
        active = nil
        change(false)
        store()
    }

    public func remove() {
        cancel()
        let restore = active != nil
        saved = nil
        preview = nil
        active = nil
        removed = true
        if restore { change(false) }
        store()
    }

    public func permitAgain() {
        guard removed else { return }
        removed = false
        store()
    }

    public func setDelay(_ value: Int) {
        guard active != nil else { return }
        saved?.delay = min(10_000, max(-10_000, value))
        store()
    }

    private func store() {
        guard persistent, !closed else { return }
        let value = Vault.SavedSubtitle(track: saved, removed: removed)
        let previous = writes
        writes = Task { [weak self, vault, edition] in
            await previous?.value
            do { try await vault.saveSubtitle(value, for: edition) }
            catch { self?.message = "Could not save this subtitle on the device." }
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !closed, !working else { return }
        message = nil
        let id = UUID()
        runID = id
        work = Task {
            defer { if id == runID { work = nil } }
            do { try Task.checkCancellation(); try await operation() }
            catch {
                guard id == runID, !Task.isCancelled else { return }
                if let issue = error as? SubtitleIssue { message = issue.localizedDescription }
                else if let issue = error as? PlaybackIssue { message = issue.localizedDescription }
                else { message = SubtitleIssue.invalid.localizedDescription }
            }
        }
    }

    public func cancel() {
        runID = UUID()
        work?.cancel()
        work = nil
    }

    public func close() {
        closed = true
        cancel()
        access = nil
        preview = nil
        saved = nil
        active = nil
    }

    func waitForCompletion() async {
        await work?.value
        await writes?.value
    }
}

#if KATER_IOS15
extension SubtitleSession: ObservableObject {}
#endif
