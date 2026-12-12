import MediaCore
import SwiftUI

@Observable @MainActor
final class Library {
    private let vault = Vault()
    private(set) var accounts: [Source: Account] = [:]
    private(set) var shelves: [Source: Shelf] = [:]
    private(set) var issues: [Source: PlaybackIssue] = [:]
    private(set) var loading: Set<Source> = []
    private(set) var restored = false
    private var temporary = Set<Source>()
    private var revision: [Source: UUID] = [:]

    var films: [Film] { shelves[.jellyfin]?.films ?? [] }
    var channels: [Channel] { Source.allCases.flatMap { shelves[$0]?.channels ?? [] } }
    var favourites: [Channel] { channels.filter { isFavourite($0) } }
    var resumed: [Film] {
        let ids = shelves[.jellyfin]?.resumeIDs ?? []
        return ids.compactMap { id in films.first { $0.id == id } }
    }

    func restore() async {
        guard !restored else { return }
        #if DEBUG && os(macOS)
            if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                let folder = Bundle.main.bundleURL.deletingLastPathComponent()
                if let password = try? String(contentsOf: folder.appending(path: "jf/test-password"), encoding: .utf8) {
                    do {
                        let account = try Account(
                            source: .jellyfin, address: "http://127.0.0.1:18792",
                            username: "Fixture", secret: password)
                        try await connect(account, remember: false)
                    } catch { issues[.jellyfin] = error as? PlaybackIssue ?? .invalidData }
                }
                do {
                    let input = try Account(source: .playlist, address: "http://127.0.0.1:18791/channels.m3u")
                    try await connect(input, remember: false)
                } catch { issues[.playlist] = error as? PlaybackIssue ?? .invalidData }
                restored = true
                return
            }
        #endif
        for source in Source.allCases {
            do {
                guard let (account, shelf) = try await vault.restore(source) else { continue }
                accounts[source] = account
                shelves[source] = shelf
            } catch { issues[source] = .keychain }
        }
        restored = true
        for source in accounts.keys { Task { await refresh(source) } }
    }

    func connect(_ input: Account, remember: Bool) async throws {
        let source = input.source
        let request = UUID()
        revision[source] = request
        loading.insert(source)
        defer { if revision[source] == request { loading.remove(source) } }
        let account = source == .jellyfin ? try await Jellyfin(input).login() : input
        do {
            let shelf = try await load(account)
            try Task.checkCancellation()
            guard revision[source] == request else { throw CancellationError() }
            if remember {
                try await vault.save(account, shelf: shelf)
                temporary.remove(source)
            } else {
                if accounts[source] != nil { try await vault.remove(source) }
                temporary.insert(source)
            }
            if let old = accounts[source], source == .jellyfin { Task { try? await Jellyfin(old).logout() } }
            accounts[source] = account
            shelves[source] = shelf
            issues[source] = nil
        } catch {
            if source == .jellyfin { try? await Jellyfin(account).logout() }
            throw error
        }
    }

    private func load(_ account: Account) async throws -> Shelf {
        if account.source == .jellyfin { return try await Jellyfin(account).library() }
        return try await IPTV(account).load()
    }

    func refresh(_ source: Source, resumeOnly: Bool = false) async {
        guard let account = accounts[source], !loading.contains(source) else { return }
        let request = UUID()
        revision[source] = request
        loading.insert(source)
        defer { if revision[source] == request { loading.remove(source) } }
        do {
            var shelf: Shelf
            if resumeOnly, source == .jellyfin, var current = shelves[source], !current.films.isEmpty {
                try await Jellyfin(account).refreshResume(&current)
                shelf = current
            } else {
                shelf = try await load(account)
            }
            guard revision[source] == request else { return }
            shelf.favourites = shelves[source]?.favourites ?? []
            shelf.languages = shelves[source]?.languages
            shelves[source] = shelf
            issues[source] = nil
            try await persist(source)
        } catch {
            if revision[source] == request { issues[source] = error as? PlaybackIssue ?? .invalidData }
        }
    }

    func preferences(for film: Film) -> TrackPreference? {
        // A resumed title uses the server selection so another device can change tracks.
        guard film.position == 0, let series = film.seriesID else { return nil }
        return shelves[.jellyfin]?.languages?[series]
    }

    func remember(_ ticket: Ticket) {
        guard let series = ticket.item.seriesID,
            let account = accounts[.jellyfin],
            ticket.item.id.hasPrefix(account.id.uuidString + "/")
        else { return }
        var values = shelves[.jellyfin]?.languages ?? [:]
        values[series] = ticket.selection
        shelves[.jellyfin]?.languages = values
        Task {
            do { try await persist(.jellyfin) } catch { issues[.jellyfin] = .keychain }
        }
    }

    private func persist(_ source: Source) async throws {
        if let account = accounts[source], let shelf = shelves[source], !temporary.contains(source) {
            try await vault.save(account, shelf: shelf)
        }
    }

    func endTemporarySessions() async {
        if temporary.contains(.jellyfin), let account = accounts[.jellyfin] {
            try? await Jellyfin(account).logout()
        }
    }

    func disconnect(_ source: Source) async {
        revision[source] = UUID()
        loading.remove(source)
        do {
            if !temporary.contains(source) { try await vault.remove(source) }
            let old = accounts.removeValue(forKey: source)
            temporary.remove(source)
            shelves[source] = nil
            issues[source] = nil
            if let old, source == .jellyfin { try? await Jellyfin(old).logout() }
        } catch { issues[source] = .keychain }
    }

    func account(for channel: Channel) -> Account? {
        accounts.values.first { channel.id.hasPrefix($0.id.uuidString + "/") }
    }

    func isFavourite(_ channel: Channel) -> Bool {
        guard let account = account(for: channel) else { return false }
        return shelves[account.source]?.favourites.contains(channel.id) == true
    }

    func toggle(_ channel: Channel) async {
        guard let source = account(for: channel)?.source else { return }
        if isFavourite(channel) {
            shelves[source]?.favourites.remove(channel.id)
        } else {
            shelves[source]?.favourites.insert(channel.id)
        }
        do { try await persist(source) } catch { issues[source] = .keychain }
    }
}
