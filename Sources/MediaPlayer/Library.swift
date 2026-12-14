import CryptoKit
import MediaCore
import SwiftUI

@Observable @MainActor
final class Library {
    private let vault: Vault
    private(set) var artwork: ArtworkStore?

    private func startArtwork(_ account: Account) {
        artwork?.close()
        let storage = temporary.contains(.jellyfin) ? nil : vault
        let store = ArtworkStore(account: account, vault: storage)
        artwork = store
        preloadArtwork(account)
    }

    private func preloadArtwork(_ account: Account) {
        guard let artwork else { return }
        let catalogue = catalogue
        var requests = [[ArtworkKey]]()
        if let hero = featuredFilm {
            requests.append(ArtworkKey.images(for: hero, cinematic: true))
        }
        #if os(tvOS)
            let firstRow = continueWatching.prefix(5)
        #else
            let firstRow = continueWatching.dropFirst().prefix(3)
        #endif
        for item in (Array(firstRow) + catalogue.nextUp.prefix(2)) {
            requests.append(ArtworkKey.images(for: item, still: item.isEpisode))
        }
        let covers =
            Array(watchlist.prefix(2)) + catalogue.recentlyAdded.prefix(3)
            + catalogue.movies.prefix(4) + catalogue.shows.prefix(2)
        requests += covers.map { ArtworkKey.images(for: $0.artwork) }
        artwork.preload(requests, account: account, vault: temporary.contains(.jellyfin) ? nil : vault)
    }

    private(set) var history: ProgressJournal?
    private(set) var resolving = false
    init(vault: Vault = Vault()) { self.vault = vault }
    private(set) var accounts: [Source: Account] = [:]
    private var index = Catalogue()
    private(set) var discovery = LibraryDiscovery()
    var folders: [Jellyfin.Collection] { shelves[.jellyfin]?.folders ?? [] }
    var boxSets: [Jellyfin.Collection] { shelves[.jellyfin]?.boxSets ?? [] }
    var actionError: String?
    private var updatingHome = false
    var catalogue: Catalogue {
        guard let pending = history?.positions, !pending.isEmpty else { return index }
        return Catalogue(films, resumeIDs: resumed.map(\.id), nextIDs: shelves[.jellyfin]?.nextIDs)
    }
    private(set) var shelves: [Source: Shelf] = [:]
    private(set) var stations = StationIndex()
    private var stationGeneration = UUID()
    private(set) var filmGeneration = UUID()
    var favouriteIDs: Set<String> {
        (shelves[.playlist]?.favourites ?? []).union(shelves[.xtream]?.favourites ?? [])
    }

    private func reindex(_ source: Source) async {
        if source == .jellyfin {
            indexFilms()
        } else {
            let generation = UUID()
            stationGeneration = generation
            let playlist = shelves[.playlist]?.channels ?? []
            let streams = shelves[.xtream]?.channels ?? []
            let snapshot = await Task.detached(priority: .userInitiated) { StationIndex(playlist + streams) }.value
            if generation == stationGeneration { stations = snapshot }
        }
    }

    private(set) var presentation = MediaLanguage()
    private var displayedFilms: [Film] = []

    func configure(_ preference: MediaLanguage) {
        guard preference != presentation else { return }
        let reload = preference.language != presentation.language
        presentation = preference
        indexFilms()
        if reload && restored && accounts[.jellyfin] != nil {
            Task { await refresh(.jellyfin) }
        }
    }

    private func indexFilms() {
        let shelf = shelves[.jellyfin]
        displayedFilms = shelf?.films.map { presentation.display($0, metadata: shelf?.metadata?[$0.titleItemID]) } ?? []
        index = Catalogue(displayedFilms, resumeIDs: shelf?.resumeIDs ?? [], nextIDs: shelf?.nextIDs)
        discovery = LibraryDiscovery(
            catalogue: index, films: displayedFilms, metadata: shelf?.metadata ?? [:],
            saved: shelf?.savedTitles ?? [])
        filmGeneration = UUID()
    }

    private(set) var issues: [Source: PlaybackIssue] = [:]
    private(set) var loading: Set<Source> = []
    private(set) var restored = false
    private var temporary = Set<Source>()
    private var revision: [Source: UUID] = [:]

    func configurationSnapshot(matchingKey: SymmetricKey) throws -> ConfigurationSnapshot {
        guard restored, !issues.values.contains(.keychain) else { throw PlaybackIssue.keychain }
        return try ConfigurationSnapshot(
            accounts: accounts, shelves: shelves, temporary: temporary,
            defaults: .standard, matchingKey: matchingKey)
    }

    var films: [Film] {
        let saved = displayedFilms
        guard let positions = history?.positions, !positions.isEmpty else { return saved }
        let pending = Dictionary(uniqueKeysWithValues: positions.map { ($0.item, $0.local) })
        var updated = saved
        for index in updated.indices {
            if let local = pending[updated[index].itemID] { updated[index].position = local }
        }
        return updated
    }
    var channels: [Channel] { stations.channels }
    var favourites: [Channel] { stations.stations(favourites: favouriteIDs) }
    var resumed: [Film] {
        let ids = shelves[.jellyfin]?.resumeIDs ?? []
        let items = films
        let pending = history?.positions ?? []
        let recent = pending.compactMap { position in items.first { $0.itemID == position.item } }
        let seen = Set(recent.map(\.id))
        let wanted = Set(ids)
        let lookup = Dictionary(
            items.lazy.filter { wanted.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recent + ids.filter { !seen.contains($0) }.compactMap { lookup[$0] }
    }

    func restore() async {
        guard !restored else { return }
        #if DEBUG && (os(macOS) || targetEnvironment(simulator))
            if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                #if os(macOS)
                    let file = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "jf/test-password")
                #else
                    let file = URL.cachesDirectory.appending(component: "local-fixture-password")
                #endif
                if let password = try? String(contentsOf: file, encoding: .utf8) {
                    do {
                        let account = try Account(
                            source: .jellyfin, address: "http://127.0.0.1:18792",
                            username: "Fixture", secret: password)
                        try await connect(account, remember: false)
                    } catch { issues[.jellyfin] = error as? PlaybackIssue ?? .invalidData }
                }
                if !ProcessInfo.processInfo.arguments.contains("--jellyfin-only") {
                    do {
                        let input = try Account(source: .playlist, address: "http://127.0.0.1:18791/channels.m3u")
                        try await connect(input, remember: false)
                    } catch { issues[.playlist] = error as? PlaybackIssue ?? .invalidData }
                }
                restored = true
                return
            }
        #endif
        for source in Source.allCases {
            do {
                guard let (account, shelf) = try await vault.restore(source) else { continue }
                accounts[source] = account
                shelves[source] = shelf
                if source == .jellyfin { indexFilms() }
                if source == .jellyfin {
                    let journal = ProgressJournal(account: account, vault: vault)
                    history = journal
                    try await journal.restore()
                    startArtwork(account)
                }
            } catch { issues[source] = .keychain }
        }
        if accounts[.playlist] != nil || accounts[.xtream] != nil { await reindex(.playlist) }
        restored = true
        for source in accounts.keys {
            // Avoid downloading a full XMLTV feed at every cold launch.
            // A manual refresh still updates both stations and listings immediately.
            if source != .jellyfin, let due = shelves[source]?.guideRefreshAfter, due > .now { continue }
            Task { await refresh(source) }
        }
    }

    private var watchRevision = UUID()
    private(set) var saving = Set<String>()

    var continueWatching: [Film] {
        var seen = Set<String>()
        return resumed.filter { seen.insert($0.titleItemID).inserted }
    }

    var featuredFilm: Film? {
        resumed.first ?? catalogue.nextUp.first ?? catalogue.recentlyAdded.first?.suggested
            ?? catalogue.movies.first?.suggested ?? catalogue.shows.first?.suggested
    }

    var watchlist: [Catalogue.Title] {
        guard let saved = shelves[.jellyfin]?.savedTitles, !saved.isEmpty else { return [] }
        return (catalogue.movies + catalogue.shows).filter { saved.contains($0.itemID) }
    }

    /// The local catalogue remains usable if optional discovery requests fail.
    func updateHome() async {
        guard let account = accounts[.jellyfin], issues[.jellyfin] == nil else { return }
        guard !updatingHome else { return }
        updatingHome = true
        defer { updatingHome = false }
        let client = Jellyfin(account)
        let token = watchRevision
        async let picks = try? client.nextEpisodes()
        async let favourites = try? client.savedTitles()
        let (next, saved) = await (picks, favourites)
        guard !Task.isCancelled, accounts[.jellyfin]?.id == account.id, var shelf = shelves[.jellyfin] else { return }
        if let next { shelf.nextIDs = next }
        if let saved, token == watchRevision, saving.isEmpty { shelf.savedTitles = saved }
        guard shelf.nextIDs != shelves[.jellyfin]?.nextIDs || shelf.savedTitles != shelves[.jellyfin]?.savedTitles
        else { return }
        shelves[.jellyfin] = shelf
        indexFilms()
        preloadArtwork(account)
        try? await persist(.jellyfin)
    }

    func members(of folder: Jellyfin.Collection) async throws -> Set<String> {
        guard let account = accounts[.jellyfin] else { throw PlaybackIssue.offline }
        let cached = shelves[.jellyfin]?.membership?[folder.id]
        if let cached, issues[.jellyfin] != nil { return cached }
        do {
            let ids = try await Jellyfin(account).members(of: folder)
            guard accounts[.jellyfin]?.id == account.id, !Task.isCancelled else { throw CancellationError() }
            if ids != cached {
                var membership = shelves[.jellyfin]?.membership ?? [:]
                membership[folder.id] = ids
                shelves[.jellyfin]?.membership = membership
                try? await persist(.jellyfin)
            }
            return ids
        } catch {
            if let cached, accounts[.jellyfin]?.id == account.id, !Task.isCancelled { return cached }
            throw error
        }
    }

    func toggleWatched(_ film: Film) async {
        guard let account = accounts[.jellyfin], saving.insert(film.id).inserted else { return }
        defer { saving.remove(film.id) }
        guard history?.positions.contains(where: { $0.item == film.itemID }) != true else {
            actionError = "Sync the saved position on Home before changing watched status."
            return
        }
        let flag = film.played != true
        do {
            try await Jellyfin(account).mark(film, played: flag)
            guard accounts[.jellyfin]?.id == account.id, var shelf = shelves[.jellyfin],
                let i = shelf.films.firstIndex(where: { $0.id == film.id })
            else { return }
            shelf.films[i].setWatched(flag)
            shelf.resumeIDs.removeAll { $0 == film.id }
            shelf.nextIDs?.removeAll { $0 == film.id }
            shelves[.jellyfin] = shelf
            indexFilms()
            try await persist(.jellyfin)
            await updateHome()
        } catch { actionError = error.localizedDescription }
    }

    func toggleSaved(_ title: Catalogue.Title) async throws {
        guard let account = accounts[.jellyfin], title.artwork.id.hasPrefix(account.id.uuidString + "/"),
            saving.insert(title.id).inserted
        else { return }
        defer { saving.remove(title.id) }
        let client = Jellyfin(account)
        let current: Set<String>
        if let cached = shelves[.jellyfin]?.savedTitles {
            current = cached
        } else {
            current = try await client.savedTitles()
        }
        guard accounts[.jellyfin]?.id == account.id else { return }
        let save = !current.contains(title.itemID)
        try await client.setFavourite(title.itemID, saved: save)
        guard accounts[.jellyfin]?.id == account.id else { return }
        watchRevision = UUID()
        var ids = shelves[.jellyfin]?.savedTitles ?? current
        if save { ids.insert(title.itemID) } else { ids.remove(title.itemID) }
        shelves[.jellyfin]?.savedTitles = ids
        indexFilms()
        try? await persist(.jellyfin)
    }

    func requestLogin(for account: Account) {
        guard account.id == accounts[.jellyfin]?.id else { return }
        issues[.jellyfin] = .rejected
    }

    func renew(password: String) async throws {
        guard let old = accounts[.jellyfin] else { throw PlaybackIssue.rejected }
        let input = try Account(
            source: .jellyfin, address: old.address.absoluteString, username: old.username, secret: password)
        try await connect(input, remember: !temporary.contains(.jellyfin), renewing: old)
    }

    func connect(_ input: Account, remember: Bool, renewing old: Account? = nil) async throws {
        try await connect(source: input.source, remember: remember, renewing: old) {
            input.source == .jellyfin ? try await Jellyfin(input).login() : input
        }
    }

    func connect(_ code: Jellyfin.QuickConnect, remember: Bool, renewing old: Account?) async throws {
        let save = old == nil ? remember : !temporary.contains(.jellyfin)
        try await connect(source: .jellyfin, remember: save, renewing: old) { try await code.login() }
    }

    private func connect(
        source: Source, remember: Bool, renewing old: Account?, authenticate: () async throws -> Account
    ) async throws {
        let request = UUID()
        revision[source] = request
        loading.insert(source)
        defer { if revision[source] == request { loading.remove(source) } }
        let account = try await authenticate()
        do {
            try Task.checkCancellation()
            if let old, !old.sameJellyfinUser(as: account) { throw PlaybackIssue.rejected }
            var shelf = try await load(account)
            if let current = accounts[source], current.sameJellyfinUser(as: account) {
                shelf.languages = shelves[source]?.languages
                shelf.selectedVersions = shelves[source]?.selectedVersions
                shelf.savedTitles = shelves[source]?.savedTitles
                shelf.nextIDs = shelves[source]?.nextIDs
            }
            try Task.checkCancellation()
            guard revision[source] == request else { throw CancellationError() }
            if source == .jellyfin {
                history = try await ProgressJournal.connect(
                    account, shelf: shelf, vault: vault, remember: remember, replacing: history)
            } else if remember {
                try await vault.save(account, shelf: shelf)
            } else if accounts[source] != nil {
                try await vault.remove(source)
            }
            if remember { temporary.remove(source) } else { temporary.insert(source) }
            if let old = accounts[source], source == .jellyfin { Task { try? await Jellyfin(old).logout() } }
            accounts[source] = account
            shelves[source] = shelf
            await reindex(source)
            guard revision[source] == request else { return }
            if source == .jellyfin { startArtwork(account) }
            issues[source] = nil
            if history?.needsRetry == true, source == .jellyfin {
                Task { await refresh(.jellyfin, resumeOnly: true) }
            }
        } catch {
            if source == .jellyfin { Task { try? await Jellyfin(account).logout() } }
            throw error
        }
    }

    private func load(_ account: Account) async throws -> Shelf {
        if account.source == .jellyfin { return try await Jellyfin(account, metadataLanguage: presentation.language).library() }
        return try await IPTV(account).load()
    }

    func refresh(_ source: Source, resumeOnly: Bool = false, stopped: String? = nil) async {
        guard let account = accounts[source], !loading.contains(source) else { return }
        let request = UUID()
        revision[source] = request
        loading.insert(source)
        defer { if revision[source] == request { loading.remove(source) } }
        do {
            if source == .jellyfin {
                try await history?.retryPending()
                guard revision[source] == request else { return }
            }
            var shelf: Shelf
            if resumeOnly, source == .jellyfin, var current = shelves[source], !current.films.isEmpty {
                try await Jellyfin(account, metadataLanguage: presentation.language).refreshResume(&current, stopped: stopped)
                shelf = current
            } else {
                shelf = try await load(account)
            }
            guard revision[source] == request else { return }
            if source != .jellyfin, let previous = shelves[source] {
                shelf.keepAvailableListings(from: previous)
            }
            if source == .jellyfin, let old = shelves[source] {
                shelf.metadata = shelf.metadata ?? old.metadata
                shelf.folders = shelf.folders ?? old.folders
                shelf.boxSets = shelf.boxSets ?? old.boxSets
                shelf.membership = old.membership
            }
            shelf.favourites = shelves[source]?.favourites ?? []
            shelf.languages = shelves[source]?.languages
            shelf.selectedVersions = shelves[source]?.selectedVersions
            shelf.savedTitles = shelves[source]?.savedTitles
            shelf.nextIDs = shelves[source]?.nextIDs
            shelves[source] = shelf
            await reindex(source)
            guard revision[source] == request else { return }
            if source == .jellyfin { preloadArtwork(account) }
            issues[source] = nil
            try await persist(source)
        } catch {
            if revision[source] == request { issues[source] = error as? PlaybackIssue ?? .invalidData }
        }
    }

    /// Reuse the normal refresh path, including the guard against a source
    /// being replaced or removed while its response is in flight.
    func refreshDueGuides(at now: Date = Date()) async {
        for source in [Source.playlist, .xtream] {
            guard !Task.isCancelled else { return }
            if issues[source] == nil, let after = shelves[source]?.guideRefreshAfter, after <= now {
                await refresh(source)
            }
        }
    }

    func resolve(_ position: PendingPosition, preferLocal: Bool) async {
        guard let history, !resolving, !loading.contains(.jellyfin) else { return }
        resolving = true
        defer { resolving = false }
        do {
            try await history.resolve(position, preferLocal: preferLocal)
            if self.history === history { await refresh(.jellyfin, resumeOnly: true) }
        } catch {
            if self.history === history { issues[.jellyfin] = error as? PlaybackIssue ?? .offline }
        }
    }

    func preferences(for film: Film) -> TrackPreference? {
        // A resumed title uses the server selection so another device can change tracks.
        guard film.position == 0, let series = film.seriesID else { return nil }
        return shelves[.jellyfin]?.languages?[series]
    }

    func rememberVersion(_ ticket: Ticket) {
        guard let account = accounts[.jellyfin], ticket.item.id.hasPrefix(account.id.uuidString + "/"),
            shelves[.jellyfin]?.selectedVersions?[ticket.item.itemID] != ticket.mediaSource else { return }
        var values = shelves[.jellyfin]?.selectedVersions ?? [:]
        values[ticket.item.itemID] = ticket.mediaSource
        shelves[.jellyfin]?.selectedVersions = values
        Task {
            do { try await persist(.jellyfin) } catch { issues[.jellyfin] = .keychain }
        }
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
            try await vault.update(account, shelf: shelf)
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
            if source == .jellyfin {
                artwork?.close()
                artwork = nil
                history?.disconnect()
                history = nil
            }
            let old = accounts.removeValue(forKey: source)
            temporary.remove(source)
            shelves[source] = nil
            issues[source] = nil
            await reindex(source)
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
        guard let account = accounts[source], !temporary.contains(source) else { return }
        do { try await vault.saveFavourites(shelves[source]?.favourites ?? [], for: account) } catch {
            if accounts[source]?.id == account.id { issues[source] = .keychain }
        }
    }
}
