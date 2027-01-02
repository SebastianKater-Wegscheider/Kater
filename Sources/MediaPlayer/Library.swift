import CryptoKit
import MediaCore
import SwiftUI
#if !os(tvOS)
    import UserNotifications
#endif

@MainActor
final class XtreamLoad: ObservableObject {
    let started = Date()
    @Published var step = IPTV.XtreamStep.signingIn

    func update(_ step: IPTV.XtreamStep) {
        self.step = step
    }
}

/// One immutable snapshot of the visible sources. Construct it off the main
/// actor for launch and server reads, then publish all dependent rows together.
private struct FilmIndex: Sendable {
    let films: [Film]
    let offsets: [String: Int]
    let catalogue: Catalogue
    let discovery: LibraryDiscovery
    let matches: TitleMatches
    let saved: [Catalogue.Title]
    #if KATER_IOS15
        let separateMovies: Bool
    #endif

    init(_ sources: [(Account, Shelf)] = [], presentation: MediaLanguage = .init()) {
        var items = [Film]()
        var positions = [String: Int]()
        var metadata = [String: TitleMetadata]()
        var favourites = Set<String>()
        var corrections = [String: MatchCorrection]()
        var resume = [String]()
        var following = [String]()
        let count = sources.reduce(0) { $0 + $1.1.films.count }
        items.reserveCapacity(count)
        positions.reserveCapacity(count)
        for (account, shelf) in sources {
            let hidden = shelf.hiddenTitles ?? []
            resume += shelf.resumeIDs
            following += shelf.nextIDs ?? []
            for film in shelf.films where !hidden.contains(film.titleItemID) {
                if positions[film.id] == nil { positions[film.id] = items.count }
                items.append(presentation.display(film, metadata: shelf.metadata?[film.titleItemID]))
            }
            for (id, value) in shelf.metadata ?? [:] where !hidden.contains(id) { metadata[account.mediaID(id)] = value }
            for id in shelf.effectiveSavedTitles { favourites.insert(account.mediaID(id)) }
            for (id, value) in shelf.matchCorrections ?? [:] { corrections[account.mediaID(id)] = value }
        }
        films = items
        offsets = positions
        catalogue = Catalogue(items, resumeIDs: resume, nextIDs: following)
        discovery = LibraryDiscovery(catalogue: catalogue, films: items, metadata: metadata, saved: favourites, scoped: true)
        matches = TitleMatches(catalogue: catalogue, metadata: metadata, corrections: corrections)
        #if KATER_IOS15
            // Catalogue already deduplicates movie IDs. Only skip matching if those
            // IDs are the grouping keys too, with no linked copies or corrections.
            let movies = catalogue.movies
            separateMovies = !matches.hasLinkedTitles && movies.allSatisfy {
                $0.id == $0.artwork.scopedTitleID
            }
        #endif
        saved = favourites.isEmpty ? [] : matches.unique((catalogue.movies + catalogue.shows).filter {
            favourites.contains($0.artwork.scopedTitleID)
        })
    }

    func film(_ id: String) -> Film? { offsets[id].map { films[$0] } }
}

#if !KATER_IOS15
@Observable
#endif
@MainActor
final class Library {
    #if !KATER_IOS15
        let music = MusicPlayback()
        var hasMusic: Bool { !music.accounts.connections.isEmpty }
    #endif
    private(set) var listening = Listening()
    var hasListening: Bool { listening.enabled }

    func matchingBooks(_ query: String) -> (series: [AudiobookSeries], books: [Audiobook]) {
        guard hasListening else { return ([], []) }
        let series = listening.shelf.series.filter { $0.name.localizedStandardContains(query) }
        let books = listening.books.filter { book in
            // A match in a shared series prefix would repeat hundreds of recordings.
            if let name = book.series?.name, name.localizedStandardContains(query) { return false }
            return book.matches(query)
        }
        return (series, books)
    }

    #if !KATER_IOS15
        var settingUpCloud = false
        var cloudWatch = UUID()
        private(set) var cloud: CloudSession
    #endif
    let rootVault: Vault
    private var vault: Vault
    #if !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
    var requestVault: Vault { vault }
    var requestPairs: [UUID: RequestPair] = [:]
    #endif
    var subtitleVault: Vault { vault }
    private(set) var trakt: TraktSession
    let defaults: UserDefaults
    init(vault: Vault = Vault(), defaults: UserDefaults = .standard, cloudStore: (any CloudStore)? = nil) {
        #if !KATER_IOS15
            cloud = CloudSession(store: cloudStore)
        #endif
        self.vault = vault
        self.rootVault = vault
        self.trakt = TraktSession(vault: vault)
        self.defaults = defaults
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var profiles: [HouseholdProfile] = []
    #if KATER_IOS15
    @Published
    #endif
    private(set) var profile = HouseholdProfile.primary
    #if KATER_IOS15
    @Published
    #endif
    private(set) var selectingProfile = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var switching = false
    private var queuedIDs: [UUID: [String]] = [:]
    private var profileSelected = false

    func editProfile(existing: Bool, name: String, currentPIN: String, pin: String) async throws {
        let saved = try await rootVault.editProfile(id: existing ? profile.id : nil, name: name,
            currentPIN: currentPIN, pin: pin)
        if existing {
            #if !KATER_IOS15
                if saved.protected { cloud.pause(self, accountChanged: false) }
            #endif
            profile = saved
        }
        profiles = try await rootVault.profiles()
    }

    /// The app uses @AppStorage for presentation. Only preferences belonging
    /// to the previous profile are moved out of the active defaults.
    private func activatePreferences(_ id: UUID) {
        let active = "household.preferences.active"
        let old = defaults.string(forKey: active) ?? HouseholdProfile.primary.id.uuidString
        guard old != id.uuidString else { return }
        let prefixes = ["playback.", "browse.", "language.", "caption.", "captions.", "mac."]
        let saved = defaults.dictionaryRepresentation().filter { entry in
            prefixes.contains { entry.key.hasPrefix($0) }
        }
        let key = "household.preferences."
        defaults.set(saved, forKey: key + old)
        for name in saved.keys { defaults.removeObject(forKey: name) }
        for (name, value) in defaults.dictionary(forKey: key + id.uuidString) ?? [:]
            where prefixes.contains(where: { name.hasPrefix($0) }) {
            defaults.set(value, forKey: name)
        }
        defaults.set(id.uuidString, forKey: active)
    }

    func switchProfile(to target: HouseholdProfile, pin: String, playback: Playback) async throws {
        guard !switching, !restoring, editing.isEmpty, playback.choice == nil else { throw PlaybackIssue.busy }
        switching = true
        defer { switching = false }
        let next = try await rootVault.openProfile(target.id, pin: pin)
        guard let actual = profiles.first(where: { $0.id == target.id }),
            editing.isEmpty, playback.choice == nil else { throw PlaybackIssue.busy }
        #if !KATER_IOS15
            cloud = cloud.changingProfile()
        #endif
        selectingProfile = true
        #if !KATER_IOS15
            await music.suspend()
        #endif
        await listening.suspend()
        listening = Listening()
        await flushFiles()
        await trakt.suspend()
        revision.removeAll()
        stationGeneration = UUID()
        restored = false
        if profileSelected {
            queuedIDs[profile.id] = playback.queue.items.map(\.id)
            playback.resetProfile()
            let old = ordered
            for account in old { await journals[account.id]?.flush() }
            await endTemporarySessions()
            for item in old { forget(item.id) }
        }
        fileLibraries = []
        showFiles = false
        fileWrites = nil
        initialErrors = [:]
        actionError = nil
        failures = [:]
        busy = []
        xtreamLoads = [:]
        saving = []
        resolvingIDs = []
        updatingHome = []
        stations = StationIndex()
        live = .init()
        refreshLineup?.cancel()
        liveWrite = nil
        persistedLive = .init()
        indexFilms()
        profile = actual
        vault = next
        trakt = TraktSession(vault: next)
        profileSelected = true
        activatePreferences(profile.id)
        await restore()
        let available = films
        for item in queuedIDs[profile.id] ?? [] {
            if let offset = index.offsets[item] { playback.queue.add(available[offset]) }
        }
        selectingProfile = false
    }

    func hide(_ film: Film, hidden: Bool) {
        guard let account = account(for: film) else { return }
        var values = libraries[account.id]?.hiddenTitles ?? []
        if hidden { values.insert(film.titleItemID) } else { values.remove(film.titleItemID) }
        libraries[account.id]?.hiddenTitles = values
        indexFilms()
        saveLocalChoices(account.id)
    }

    var hiddenFilms: [Film] {
        visibleServers.flatMap { account -> [Film] in
            guard let shelf = libraries[account.id], var wanted = shelf.hiddenTitles else { return [] }
            return shelf.films.filter { wanted.remove($0.titleItemID) != nil }
        }
    }

    #if !os(tvOS)
        private var transfers: [String: Task<Void, Never>] = [:]
        #if KATER_IOS15
        @Published
        #endif
        private(set) var received: [String: Int64] = [:]
        #if KATER_IOS15
        @Published
        #endif
        private(set) var downloadErrors: [String: String] = [:]

        var downloadHome: DownloadHome {
            var issues = ordered.map { failures[$0.id] }
            if hasListening { issues.append(listening.catalogueIssue) }
            return DownloadHome(sources: issues)
        }

        func retryUnavailableSources(automatic: Bool = false) async {
            let jobs = ordered.compactMap { account -> Task<Void, Never>? in
                guard let issue = failures[account.id], issue != .rejected, issue != .keychain,
                    !automatic || issue == .offline else { return nil }
                return Task { await refresh(connection: account.id) }
            }
            if let issue = listening.catalogueIssue, issue != .rejected, issue != .keychain,
                !automatic || issue == .offline {
                await listening.refresh(force: true)
            }
            for job in jobs { await job.value }
        }

        var offlineCopies: [OfflineCopy] {
            visibleServers.flatMap { account -> [OfflineCopy] in
                guard let shelf = libraries[account.id] else { return [] }
                return (shelf.downloads ?? [:]).values.filter {
                    shelf.hiddenTitles?.contains($0.film.titleItemID) != true
                }
            }.sorted { $0.film.name.localizedStandardCompare($1.film.name) == .orderedAscending }
        }

        private var validatedDownloads = Set<UUID>()

        func isAvailable(_ copy: OfflineCopy) -> Bool {
            validatedDownloads.contains(copy.id) && index.offsets[copy.film.id] != nil
                && matchingDownload(copy.film, preferredSource: copy.source)?.id == copy.id
        }

        var readyVideos: [OfflineCopy] { offlineCopies.filter { isAvailable($0) } }

        func checkDownloads() async {
            if restored { await listening.checkDownloads() }
            for account in visibleServers {
                guard let entries = libraries[account.id]?.downloads, !entries.isEmpty,
                    let directory = try? await vault.downloadDirectory(account.id) else { continue }
                let copies = entries.values.filter { $0.digest != nil }
                let present = await Task.detached(priority: .userInitiated) {
                    Set(copies.filter { $0.hasCompleteFile(in: directory) }.map(\.id))
                }.value
                guard connections[account.id] == account else { continue }
                for copy in copies where libraries[account.id]?.downloads?[copy.film.itemID]?.id == copy.id {
                    if present.contains(copy.id) { validatedDownloads.insert(copy.id) }
                    else { validatedDownloads.remove(copy.id) }
                }
            }
        }

        func pausedByteCount(_ copy: OfflineCopy) async -> Int64? {
            guard copy.digest == nil, let account = account(for: copy.film),
                shelf(for: copy.film)?.downloads?[copy.film.itemID]?.id == copy.id,
                let directory = try? await vault.downloadDirectory(account.id) else { return nil }
            return await DownloadWriter(file: copy.file(in: directory), size: copy.bytes).pausedByteCount()
        }

        func download(_ film: Film) {
            guard let account = account(for: film), account.source == .jellyfin, !isTemporary(account.id), transfers[film.id] == nil,
                !switching, !editing.contains(account.id), shelf(for: film)?.downloads?[film.itemID]?.digest == nil
            else { return }
            downloadErrors[film.id] = nil
            received[film.id] = 0
            transfers[film.id] = Task {
                defer {
                    received[film.id] = nil
                    transfers[film.id] = nil
                }
                do {
                    let id = account.id
                    let previous = libraries[id]?.downloads?[film.itemID]
                    let plan = try await Jellyfin(account).downloadPlan(for: film, previous: previous,
                        enableMPV: ViewingPreferences.enableMPV, preference: preferences(for: film))
                    try Task.checkCancellation()
                    guard self.account(for: film) == account else { return }
                    let directory = try await vault.downloadDirectory(id)
                    try Task.checkCancellation()
                    var entries = libraries[id]?.downloads ?? [:]
                    let copy = plan.copy
                    entries[film.itemID] = copy
                    libraries[id]?.downloads = entries
                    try await persist(id)
                    let writer = DownloadWriter(file: copy.file(in: directory), size: copy.bytes)
                    let digest = try await writer.run(source: plan.source) { [weak self] total in
                        await self?.reportDownload(film.id, bytes: total)
                    }
                    try Task.checkCancellation()
                    guard self.account(for: film) == account, libraries[id]?.downloads?[film.itemID]?.id == copy.id else { return }
                    libraries[id]?.downloads?[film.itemID]?.digest = digest
                    validatedDownloads.insert(copy.id)
                    try await persist(id)
                } catch {
                    if !Task.isCancelled, self.account(for: film) == account {
                        downloadErrors[film.id] = (error as? DownloadError)?.localizedDescription
                            ?? (error as? PlaybackIssue)?.localizedDescription ?? "Download interrupted. Try again."
                    }
                }
            }
        }

        private func reportDownload(_ id: String, bytes: Int64) { received[id] = bytes }
        func pauseDownload(_ film: Film) { transfers[film.id]?.cancel() }

        private func stopTransfers(_ id: UUID? = nil) async {
            let jobs = transfers.filter { key, _ in id.map { key.hasPrefix($0.uuidString + "/") } ?? true }
            for task in jobs.values { task.cancel() }
            for task in jobs.values { await task.value }
        }

        func removeDownload(_ copy: OfflineCopy) async throws {
            let film = copy.film
            guard let account = account(for: film), shelf(for: film)?.downloads?[film.itemID]?.id == copy.id
            else { throw PlaybackIssue.missing }
            pauseDownload(film)
            await transfers[film.id]?.value
            let directory = try await vault.downloadDirectory(account.id)
            guard self.account(for: film) == account else { return }
            guard shelf(for: film)?.downloads?[film.itemID]?.id == copy.id else { throw PlaybackIssue.missing }
            try copy.remove(in: directory)
            validatedDownloads.remove(copy.id)
            journals[account.id]?.discardAcknowledgement(for: copy.id)
            libraries[account.id]?.downloads?[film.itemID] = nil
            downloadErrors[film.id] = nil
            try await persist(account.id)
        }

        func matchingDownload(_ film: Film, preferredSource: String?) -> OfflineCopy? {
            guard !switching, let account = account(for: film), account.source == .jellyfin,
                !editing.contains(account.id), let shelf = libraries[account.id],
                shelf.hiddenTitles?.contains(film.titleItemID) != true,
                let saved = shelf.downloads?[film.itemID], validatedDownloads.contains(saved.id),
                index.offsets[film.id] != nil, saved.matches(film, preferredSource: preferredSource)
            else { return nil }
            return saved
        }

        func openDownload(_ copy: OfflineCopy) async throws -> FilePlayback {
            guard let account = account(for: copy.film),
                let saved = shelf(for: copy.film)?.downloads?[copy.film.itemID], saved.id == copy.id,
                let film = films.first(where: { $0.id == copy.film.id }) else { throw PlaybackIssue.missing }
            let folder = try await vault.downloadDirectory(account.id)
            guard self.account(for: film) == account, matchingDownload(film, preferredSource: nil)?.id == saved.id
            else { throw PlaybackIssue.rejected }
            do { return try FilePlayback(download: saved, directory: folder, film: film) }
            catch {
                validatedDownloads.remove(saved.id)
                throw error
            }
        }
    #endif

    var showFiles = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var fileLibraries = [FileLibrary]()
    private var fileWrites: Task<Void, Never>?
    private(set) var fileRevision = UUID()

    func tmdbToken() async throws -> String? { try await vault.tmdbToken() }
    func rememberTMDB(_ token: String?) async throws { try await vault.saveTMDBToken(token) }

    var hasTMDBMatches: Bool {
        trakt.hasTMDBTransfers || fileLibraries.contains { $0.index.hasTMDBMatches }
    }

    func removeTMDBMatches(all: Bool = false) {
        guard !switching, !selectingProfile else { return }
        trakt.removeTMDBMatches(all: all)
        var changed = false
        for index in fileLibraries.indices {
            if fileLibraries[index].index.removeTMDBMatches(all: all) { changed = true }
        }
        if changed { saveFiles() }
    }

    func store(_ library: FileLibrary) {
        if let index = fileLibraries.firstIndex(where: { $0.id == library.id }) {
            fileLibraries[index] = library
        } else { fileLibraries.append(library) }
        saveFiles()
    }

    func removeFiles(_ id: UUID) {
        Task { [vault] in await vault.removeSubtitles(owner: id) }
        fileLibraries.removeAll { $0.id == id }
        saveFiles()
    }

    func recordFile(_ file: FilePlayback, seconds: Double) {
        guard let index = fileLibraries.firstIndex(where: { $0.id == file.library }) else { return }
        fileLibraries[index].index.choices[file.item.itemID, default: .init()].seconds = seconds
        saveFiles()
    }

    private func saveFiles() {
        let state = fileLibraries
        let previous = fileWrites
        let revision = UUID()
        fileRevision = revision
        fileWrites = Task { [vault] in
            await previous?.value
            guard fileRevision == revision else { return }
            do { try await vault.saveFileLibraries(state) }
            catch { actionError = PlaybackIssue.keychain.localizedDescription }
        }
    }

    func flushFiles() async { await fileWrites?.value }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var connections: [UUID: Account] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var libraries: [UUID: Shelf] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var failures: [UUID: PlaybackIssue] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var busy = Set<UUID>()
    private var xtreamLoads: [UUID: XtreamLoad] = [:]
    var initialXtreamLoad: XtreamLoad? {
        for account in list(.xtream) {
            if let request = revision[account.id], let progress = xtreamLoads[request] { return progress }
        }
        return nil
    }
    private(set) var journals: [UUID: ProgressJournal] = [:]
    private var images: [UUID: ArtworkStore] = [:]
    private var temporary = Set<UUID>()
    private var revision: [UUID: UUID] = [:]
    #if KATER_IOS15
    private var serverForeground = true
    #else
    @ObservationIgnored private var serverForeground = true
    #endif
    #if KATER_IOS15
    private var jellyfinUpdates: [UUID: JellyfinUpdates] = [:]
    #else
    @ObservationIgnored private var jellyfinUpdates: [UUID: JellyfinUpdates] = [:]
    #endif
    private var editing = Set<UUID>()
    private var initialErrors: [Source: PlaybackIssue] = [:]
    private var resolvingIDs = Set<UUID>()
    private var updatingHome = Set<UUID>()
    private var updatedHome: [UUID: (shelf: Date, read: Date)] = [:]
    private var watchRevision: [UUID: UUID] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var saving = Set<String>()
    #if KATER_IOS15
    @Published
    #endif
    private(set) var restored = false
    private var restoring = false
    #if KATER_IOS15
    @Published
    #endif
    var actionError: String?

    var ordered: [Account] {
        connections.values.sorted { a, b in
            let comparison = a.label.localizedStandardCompare(b.label)
            return comparison == .orderedSame ? a.id.uuidString < b.id.uuidString : comparison == .orderedAscending
        }
    }
    var servers: [Account] { ordered.filter { $0.source.isMediaServer } }
    var visibleServers: [Account] { servers.filter { libraries[$0.id]?.accessRevoked != true } }
    func list(_ source: Source) -> [Account] { ordered.filter { $0.source == source } }
    func visible(_ source: Source) -> [Account] {
        list(source).filter { libraries[$0.id]?.accessRevoked != true }
    }
    func isTemporary(_ id: UUID) -> Bool { temporary.contains(id) }

    // Type-level summaries for setup, diagnostics and the single-source fixture runner.
    var accounts: [Source: Account] {
        Dictionary(ordered.map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
    }
    var issues: [Source: PlaybackIssue] {
        var summary = initialErrors
        for account in ordered {
            if let error = failures[account.id] { summary[account.source] = error }
        }
        return summary
    }
    var loading: Set<Source> { Set(busy.compactMap { connections[$0]?.source }) }
    var shelves: [Source: Shelf] { accounts.compactMapValues { libraries[$0.id] } }
    var history: ProgressJournal? { servers.first.flatMap { journals[$0.id] } }
    var resolving: Bool { !resolvingIDs.isEmpty }

    private func owner(_ key: String) -> Account? {
        let end = key.utf8.firstIndex(of: 0x2F) ?? key.endIndex
        guard let id = UUID(uuidString: String(key[..<end])) else { return nil }
        return libraries[id]?.accessRevoked == true ? nil : connections[id]
    }
    func account(for film: Film) -> Account? { owner(film.id) }
    func account(for channel: Channel) -> Account? { owner(channel.id) }
    func shelf(for film: Film) -> Shelf? { account(for: film).flatMap { libraries[$0.id] } }
    func history(for film: Film) -> ProgressJournal? { account(for: film).flatMap { journals[$0.id] } }
    func artwork(for film: Film) -> ArtworkStore? { account(for: film).flatMap { images[$0.id] } }
    func isSaved(_ title: Catalogue.Title) -> Bool { shelf(for: title.artwork)?.effectiveSavedTitles.contains(title.itemID) == true }

    private func startArtwork(_ account: Account, preload: Bool = true) {
        images[account.id]?.close()
        images[account.id] = ArtworkStore(account: account, vault: temporary.contains(account.id) ? nil : vault)
        if preload { preloadArtwork(account) }
    }

    private func preloadArtwork(_ account: Account) {
        guard let artwork = images[account.id] else { return }
        let catalogue = catalogue
        var requests = [[ArtworkKey]]()
        #if KATER_IOS15
            var items = [featuredFilm].compactMap { $0 }
            items += continueWatching.prefix(3)
            items += catalogue.nextUp.prefix(3)
            let covers = Array(watchlist.prefix(3)) + discovery.movies.prefix(3) + discovery.shows.prefix(3)
            requests = (items + covers.map(\.suggested)).filter { account.owns($0.id) }.map {
                ArtworkKey.compactPosters(for: $0, hideSpoilers: true)
            }
        #else
            if let hero = featuredFilm, account.owns(hero.id) {
                requests.append(ArtworkKey.images(for: hero, cinematic: true))
            }
            for item in (Array(continueWatching.prefix(5)) + catalogue.nextUp.prefix(2)) where account.owns(item.id) {
                requests.append(ArtworkKey.images(for: item, still: item.isEpisode))
            }
            let covers = Array(watchlist.prefix(2)) + catalogue.recentlyAdded.prefix(3)
                + catalogue.movies.prefix(4) + catalogue.shows.prefix(2)
            requests += covers.filter { account.owns($0.artwork.id) }.map { ArtworkKey.images(for: $0.artwork) }
        #endif
        artwork.preload(requests, account: account, vault: temporary.contains(account.id) ? nil : vault)
    }

    private func preloadLibrary(_ account: Account) {
        guard account.source == .jellyfin, serverForeground, !temporary.contains(account.id),
            let store = images[account.id], let shelf = libraries[account.id] else { return }
        let catalogue = catalogue
        var seen = Set<String>()
        var covers = [ArtworkKey]()
        var extras = [ArtworkKey]()
        for list in [catalogue.recentlyAdded, catalogue.shows, catalogue.movies] {
            for title in list where account.owns(title.artwork.id) && seen.insert(title.id).inserted {
                let film = title.artwork
                #if KATER_IOS15
                    covers += ArtworkKey.compactPosters(for: film, hideSpoilers: true)
                #else
                    covers += ArtworkKey.images(for: film, hideSpoilers: true)
                    if let tag = shelf.metadata?[title.itemID]?.logo {
                        extras.append(ArtworkKey(title.itemID, tag: tag, logo: true))
                    }
                    if let id = film.backdropID, let tag = film.backdropTag {
                        extras.append(ArtworkKey(id, tag: tag, backdrop: true, width: 1440))
                    }
                #endif
                if seen.count >= 500 { break }
            }
            if seen.count >= 500 { break }
        }
        store.preloadLibrary(covers + extras)
    }

    #if KATER_IOS15
    @Published
    #endif
    private var index = FilmIndex()
    var discovery: LibraryDiscovery { index.discovery }
    var matches: TitleMatches { index.matches }
    var folders: [MediaCollection] { collections(\.folders) }
    var boxSets: [MediaCollection] { collections(\.boxSets) }
    private func collections(_ path: KeyPath<Shelf, [MediaCollection]?>) -> [MediaCollection] {
        visibleServers.flatMap { account in
            (libraries[account.id]?[keyPath: path] ?? []).map { $0.scoped(to: account) }
        }
    }
    var resumeIDs: [String] { visibleServers.flatMap { libraries[$0.id]?.resumeIDs ?? [] } }
    private var nextIDs: [String] { visibleServers.flatMap { libraries[$0.id]?.nextIDs ?? [] } }
    private typealias Projection = (positions: [String: Double], resume: [String], catalogue: Catalogue)
    #if KATER_IOS15
    private var projection: Projection?
    #else
    @ObservationIgnored private var projection: Projection?
    #endif
    var catalogue: Catalogue {
        let positions = Dictionary(uniqueKeysWithValues: pending)
        guard !positions.isEmpty else { projection = nil; return index.catalogue }
        let resume = resumed.map(\.id)
        if let projection, projection.positions == positions, projection.resume == resume { return projection.catalogue }
        let value = Catalogue(applying(positions), resumeIDs: resume, nextIDs: nextIDs)
        projection = (positions, resume, value)
        return value
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var live = LivePreferences()
    private var liveWrite: Task<Void, Never>?
    private var persistedLive = LivePreferences()
    private var refreshLineup: Task<Void, Never>?

    func updateLive(_ edit: (inout LivePreferences) -> Void) {
        var next = live
        edit(&next)
        guard next != live else { return }
        let rebuild = next.original != live.original || next.organisation != live.organisation
        live = next
        if rebuild {
            refreshLineup?.cancel()
            refreshLineup = Task { [profileID = profile.id] in
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                if profile.id == profileID, !switching { await reindex(.playlist) }
            }
        }
        persistLivePreferences()
    }

    private func persistLivePreferences() {
        let saved = Set(connections.values.filter { !$0.source.isMediaServer && !isTemporary($0.id) }.map(\.id))
        let snapshot = saved.isEmpty ? LivePreferences() : live.restricted(to: saved)
        guard snapshot != persistedLive else { return }
        persistedLive = snapshot
        let previous = liveWrite
        liveWrite = Task { [vault, profileID = profile.id] in
            await previous?.value
            do { try await vault.saveLivePreferences(snapshot) }
            catch { if profile.id == profileID { actionError = PlaybackIssue.keychain.localizedDescription } }
        }
    }

    private func pruneLive() {
        let remaining = Set(connections.values.filter { !$0.source.isMediaServer }.map(\.id))
        updateLive { $0 = remaining.isEmpty ? .init() : $0.restricted(to: remaining) }
    }

    func recordTune(_ channel: Channel) {
        guard account(for: channel) != nil, channel.replayTitle == nil else { return }
        updateLive { $0.visited(channel.id) }
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var stations = StationIndex()
    private var stationGeneration = UUID()
    private(set) var filmGeneration = UUID()
    var favouriteIDs: Set<String> { libraries.values.reduce(into: Set<String>()) { $0.formUnion($1.favourites) } }

    private func reindex(_ source: Source) async {
        if source.isMediaServer { indexFilms(); return }
        let generation = UUID()
        stationGeneration = generation
        let live = visible(.playlist) + visible(.xtream)
        let channels = live.flatMap { libraries[$0.id]?.channels ?? [] }
        let options = self.live
        let snapshot = await Task.detached(priority: .userInitiated) {
            StationIndex(channels, preferences: options)
        }.value
        if generation == stationGeneration { stations = snapshot }
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var presentation = MediaLanguage()
    private var indexing = UUID()
    private var rebuilding: Task<Void, Never>?

    func configure(_ preference: MediaLanguage) {
        guard preference != presentation else { return }
        let reload = preference.language != presentation.language
        presentation = preference
        indexFilms()
        if reload && restored { Task { await refreshServers() } }
    }

    private var filmSources: [(Account, Shelf)] {
        visibleServers.compactMap { account in libraries[account.id].map { (account, $0) } }
    }

    private func publish(_ snapshot: FilmIndex) {
        indexing = UUID()
        projection = nil
        index = snapshot
        indexHistory()
        filmGeneration = UUID()
    }

    /// Visibility, account and profile changes must take effect before yielding.
    private func indexFilms() {
        rebuilding?.cancel()
        rebuilding = nil
        publish(FilmIndex(filmSources, presentation: presentation))
    }

    private func rebuildFilms() async {
        indexing = UUID()
        if let rebuilding { await rebuilding.value; return }
        // Several sources can finish together. Build at most one snapshot
        // at a time and fold further changes into the next pass.
        let job = Task {
            while !Task.isCancelled {
                let token = indexing
                let sources = filmSources
                let snapshot = await Task.detached(priority: .userInitiated) { [presentation] in
                    FilmIndex(sources, presentation: presentation)
                }.value
                guard !Task.isCancelled else { return }
                if token == indexing {
                    rebuilding = nil
                    publish(snapshot)
                    return
                }
            }
        }
        rebuilding = job
        await job.value
    }

    func configurationSnapshot(matchingKey: SymmetricKey) throws -> ConfigurationSnapshot {
        guard restored, !issues.values.contains(.keychain) else { throw PlaybackIssue.keychain }
        return try ConfigurationSnapshot(connections: ordered, libraries: libraries, ephemeral: temporary,
            defaults: .standard, matchingKey: matchingKey)
    }

    private var pending: [(String, Double)] {
        visibleServers.flatMap { account in
            (journals[account.id]?.positions ?? []).map { (account.mediaID($0.item), $0.local) }
        }
    }
    var films: [Film] {
        applying(Dictionary(uniqueKeysWithValues: pending))
    }
    #if KATER_IOS15
        var separateMovies: Bool { index.separateMovies }

        func compactFilm(_ id: String) -> Film? {
            guard var film = index.film(id) else { return nil }
            if let local = pending.first(where: { $0.0 == id }) { film.position = local.1 }
            return film
        }
    #endif

    private func applying(_ positions: [String: Double]) -> [Film] {
        var updated = index.films
        for (id, local) in positions {
            if let offset = index.offsets[id] { updated[offset].position = local }
        }
        return updated
    }
    var channels: [Channel] { stations.lineup }
    var favourites: [Channel] { stations.stations(favourites: favouriteIDs) }
    var resumed: [Film] {
        let changes = pending
        let positions = Dictionary(uniqueKeysWithValues: changes)
        let ids = changes.map(\.0) + resumeIDs
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted, var film = index.film(id), !isDismissed(film) else { return nil }
            if let local = positions[id] { film.position = local }
            return film
        }
    }

    #if DEBUG && targetEnvironment(simulator)
        func installRejectedPlayback(_ playback: Playback, scenario: String) async throws {
            let source = Source(rawValue: scenario) ?? .jellyfin
            let other = try Account(source: source, address: "https://first.invalid", username: "Alex", name: "Cliffs")
            let port = ProcessInfo.processInfo.environment["KATER_RENEW_PORT"].flatMap(UInt16.init)
            let address = port.map { "http://127.0.0.1:\($0)" } ?? "https://second.invalid"
            let account = try Account(source: source, address: address, username: "Robin", name: "Valley")
            for item in [other, account] where item != account || scenario != "Removed" {
                connections[item.id] = item
                libraries[item.id] = Shelf()
                temporary.insert(item.id)
            }
            restored = true
            // Present the rejected choice from the browsing scene. At launch
            // the tvOS focus engine is still assigning focus to the sidebar.
            #if os(tvOS)
                try await Task.sleep(for: .seconds(2))
            #endif
            if scenario == "File" || scenario == "Network" {
                playback.rejectFixture(.file(.deniedPreview(network: scenario == "Network")))
            } else {
                let film = try JSONDecoder().decode(Film.self, from: JSONSerialization.data(withJSONObject: [
                    "id": account.mediaID("1"), "itemID": "1", "title": "Hill", "overview": "", "position": 42, "duration": 600,
                ]))
                requestLogin(for: account)
                playback.rejectFixture(.film(film, account))
            }
        }
    #endif

    #if DEBUG && targetEnvironment(simulator) && !KATER_IOS15
        /// A local menu and layout fixture. Do not load any existing
        /// sources, checkpoints or credentials from the simulator.
        private func mixedPreview() async throws {
            let video = try Account(source: .jellyfin, address: "http://127.0.0.1:18957/video", username: "Alex", name: "Studio")
            let empty = ProcessInfo.processInfo.arguments.contains("--empty-mixed-music")
            let dated = ProcessInfo.processInfo.arguments.contains("--library-additions")
            let illustrated = ProcessInfo.processInfo.arguments.contains("--mixed-artwork")
            var shelf = Shelf()
            let titles = ["Blue Line", "North Shore", "Half Light", "Northern Run", "Harbour Lights",
                          "North Passage", "Desert Sky", "Tidal Pool", "Harbour Lights", "Undated"]
            for (index, title) in titles.prefix(dated ? titles.count : 4).enumerated() {
                let item = String(index)
                var json: [String: Any] = [
                    "id": video.mediaID(item), "itemID": item, "title": title,
                    "overview": "", "position": index < 3 ? 410 : 0, "duration": 1800,
                ]
                if illustrated && index != 9 {
                    json["imageID"] = item
                    json["backdropID"] = item
                    json["stillID"] = item
                }
                if dated && index < 9 {
                    json["added"] = "2026-03-1" + String(9 - index) + "T20:04:00Z"
                    json["year"] = 2026 - index
                }
                if [2, 3, 5, 8].contains(index) {
                    json["series"] = index == 2 ? "A very long series title far beyond the first visible card" : title
                    json["title"] = index == 2 ? "The last ferry home after a long, bright and particularly windy night" : "Arrival"
                    if illustrated && index == 8 { json["title"] = "Harbour Lights" }
                    json["episode"] = "S2 E1"
                    json["seriesID"] = "show-" + item
                    json["seasonNumber"] = 2
                    json["episodeNumber"] = 1
                }
                shelf.films.append(try JSONDecoder().decode(Film.self, from: JSONSerialization.data(withJSONObject: json)))
            }
            shelf.resumeIDs = shelf.films.prefix(3).map(\.id)
            shelf.nextIDs = [video.mediaID("3")]
            temporary.insert(video.id)
            connections[video.id] = video
            if ProcessInfo.processInfo.arguments.contains("--personal-home") {
                let info: [String: Any] = ["genres": ["Drama"], "people": ["Robin Page"], "rating": 8.0]
                let genre = try JSONDecoder().decode(TitleMetadata.self, from: JSONSerialization.data(withJSONObject: info))
                shelf.metadata = ["0": genre, "6": genre, "show-5": genre]
            }
            if ProcessInfo.processInfo.arguments.contains("--short-home") {
                shelf.films = shelf.films.filter { ["0", "6", "show-5", "5"].contains($0.itemID) }
                shelf.resumeIDs = Array(shelf.resumeIDs.prefix(1))
                shelf.nextIDs = []
            }
            if ProcessInfo.processInfo.arguments.contains("--fresh-home") {
                shelf.resumeIDs = []
                for i in shelf.films.indices { shelf.films[i].position = 0 }
            }
            let emptyLibrary = ProcessInfo.processInfo.arguments.contains("--empty-additions")
            libraries[video.id] = emptyLibrary ? Shelf() : shelf
            if ProcessInfo.processInfo.arguments.contains("--stale-additions") { failures[video.id] = .offline }
            indexFilms()
            if illustrated { startArtwork(video) }
            try await listening.installMixedPreview(dated: dated, empty: emptyLibrary, illustrated: illustrated)
            listening.music = music
            music.library = self
            let preview = Vault(service: empty ? "test.kater.ui.empty-mixed" : "test.kater.ui.mixed-home")
            music.accounts.activate(profile: profile, vault: preview)
            await music.accounts.restore()
            if music.accounts.connections.isEmpty {
                let path = empty ? "quiet" : "editsdemo"
                _ = try await music.accounts.save(service: .droppedNeedle, address: "http://127.0.0.1:18957/" + path,
                    credential: .password(username: "demo", password: "demo"))
            }
        }
    #endif

    private func restoreListening() async {
        await listening.restore(vault: vault, defaults: defaults)
    }

    func restore() async {
        guard !restored, !restoring else { return }
        restoring = true
        defer { restoring = false }
        #if DEBUG && (os(macOS) || targetEnvironment(simulator))
            if ProcessInfo.processInfo.arguments.contains("--lineup-fixture"),
                let input = try? Account(source: .playlist, address: "https://example.invalid/fixture.m3u") {
                temporary.insert(input.id)
                connections[input.id] = input
                let boundary = ProcessInfo.processInfo.arguments.contains("--guide-boundary") ? Date.now.addingTimeInterval(38) : nil
                let sample = await Task.detached { GuidePreview.largeLineup(input, changeAt: boundary) }.value
                libraries[input.id] = sample
                await reindex(.playlist)
                #if targetEnvironment(simulator) && !KATER_IOS15
                    if ProcessInfo.processInfo.arguments.contains("--mixed-home-fixture") { try? await mixedPreview() }
                #endif
                if let group = stations.visibleGroups.first {
                    live.scope = group.id
                    live.pinned = [group.id]
                }
                restored = true
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                #if os(macOS)
                    let file = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "jf/test-password")
                #else
                    let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local-fixture-password")
                #endif
                if let password = try? String(contentsOf: file, encoding: .utf8) {
                    do {
                        let account = try Account(
                            source: .jellyfin, address: "http://127.0.0.1:18792",
                            username: "Fixture", secret: password)
                        try await connect(account, remember: false)
                    } catch { initialErrors[.jellyfin] = error as? PlaybackIssue ?? .invalidData }
                }
                if !ProcessInfo.processInfo.arguments.contains("--jellyfin-only") {
                    do {
                        let playlist = ProcessInfo.processInfo.arguments.contains("--catch-up-fixture")
                            ? "catch-up.m3u" : "channels.m3u"
                        let input = try Account(source: .playlist, address: "http://127.0.0.1:18791/\(playlist)")
                        try await connect(input, remember: false)
                    } catch { initialErrors[.playlist] = error as? PlaybackIssue ?? .invalidData }
                }
                restored = true
                return
            }
        #endif
        if !profileSelected {
            do {
                profiles = try await rootVault.profiles()
                guard profiles.count == 1, let primary = profiles.first, !primary.protected else {
                    selectingProfile = true
                    return
                }
                profile = primary
                profileSelected = true
            } catch {
                actionError = PlaybackIssue.keychain.localizedDescription
                selectingProfile = true
                return
            }
        }
        #if !KATER_IOS15
            listening.music = music
            music.library = self
            music.accounts.activate(profile: profile, vault: vault)
            async let musicReady: Void = music.restore()
        #endif
        async let booksReady: Void = restoreListening()
        async let traktReady: Void = trakt.restore()
        do {
            do { live = try await vault.livePreferences(); persistedLive = live }
            catch { actionError = PlaybackIssue.keychain.localizedDescription }
            do { fileLibraries = try await vault.fileLibraries() }
            catch { actionError = PlaybackIssue.keychain.localizedDescription }
            for id in try await vault.connectionIDs() {
                do {
                    guard let (account, shelf) = try await vault.restore(connection: id) else { continue }
                    connections[id] = account
                    libraries[id] = shelf
                    if shelf.accessRevoked == true { failures[id] = .rejected }
                    if account.source.isMediaServer {
                        let journal = ProgressJournal(account: account, vault: vault)
                        journals[id] = journal
                        try await journal.restore()
                    }
                } catch {
                    if connections[id] != nil { failures[id] = .keychain }
                    else { initialErrors[.jellyfin] = .keychain }
                }
            }
        } catch { initialErrors[.jellyfin] = .keychain }
        async let filmsReady: Void = rebuildFilms()
        #if !os(tvOS)
            async let downloadsReady: Void = checkDownloads()
        #endif
        if !visible(.playlist).isEmpty || !visible(.xtream).isEmpty { await reindex(.playlist) }
        #if !KATER_IOS15
            await musicReady
        #endif
        await booksReady
        await traktReady
        await filmsReady
        #if !os(tvOS)
            await downloadsReady
        #endif
        for account in visibleServers where !account.usesEmbyConnect { startArtwork(account, preload: false) }
        restored = true
        for account in ordered where failures[account.id] == nil {
            observeJellyfin(account)
            if !account.source.isMediaServer, let due = libraries[account.id]?.guideRefreshAfter, due > .now { continue }
            if account.usesEmbyConnect {
                Task { await restoreEmby(account) }
            } else {
                let language = account.source == .plex ? nil : presentation.language
                let recent = account.source.isMediaServer && libraries[account.id]?.canResumeOnLaunch(language: language) == true
                if recent, let observer = jellyfinUpdates[account.id] {
                    observer.request(.activation)
                } else {
                    Task { [vault] in
                        guard self.vault === vault, connections[account.id] == account else { return }
                        await refresh(connection: account.id, resumeOnly: recent, guideOnly: !account.source.isMediaServer)
                    }
                }
                if account.source.isMediaServer {
                    Task(priority: .utility) { [vault] in
                        guard self.vault === vault, connections[account.id] == account else { return }
                        preloadArtwork(account)
                    }
                }
            }
        }
    }

    private func restoreEmby(_ account: Account) async {
        do {
            try await connect(remember: true, replacing: account, requireSame: true) {
                try await EmbyConnect().renew(account)
            }
        } catch {
            guard connections[account.id] == account, !Task.isCancelled, !(error is CancellationError) else { return }
            if error as? PlaybackIssue == .rejected {
                revoke(account)
                await saveRevocation(account)
            } else {
                failures[account.id] = error as? PlaybackIssue ?? .invalidData
            }
        }
    }

    func isDismissed(_ film: Film) -> Bool {
        shelf(for: film)?.dismissedTitles?.contains(film.titleItemID) == true
    }

    func dismiss(_ film: Film, hidden: Bool) {
        guard let id = account(for: film)?.id, isDismissed(film) != hidden else { return }
        var values = libraries[id]?.dismissedTitles ?? []
        if hidden { values.insert(film.titleItemID) } else { values.remove(film.titleItemID) }
        libraries[id]?.dismissedTitles = values
        saveLocalChoices(id)
    }

    func saveGroup(_ group: LibraryGroup, on id: UUID, remove: Bool = false) {
        guard connections[id] != nil, libraries[id]?.accessRevoked != true else { return }
        var groups = libraries[id]?.groups ?? []
        groups.removeAll { $0.id == group.id }
        if !remove { groups.append(group) }
        libraries[id]?.groups = groups
        saveLocalChoices(id)
    }

    func correct(_ title: Catalogue.Title, as correction: MatchCorrection?) {
        guard let id = account(for: title.artwork)?.id else { return }
        var values = libraries[id]?.matchCorrections ?? [:]
        values[title.itemID] = correction
        libraries[id]?.matchCorrections = values
        indexFilms()
        saveLocalChoices(id)
    }

    func link(_ title: Catalogue.Title, to target: Catalogue.Title) {
        guard title.series == target.series, target.id != title.id else { return }
        let group = MatchCorrection.group(UUID())
        let copies = matches.copies(of: target.artwork)
        var changed = Set<UUID>()
        for copy in (copies.isEmpty ? [target] : copies) + [title] {
            guard let id = account(for: copy.artwork)?.id else { return }
            var values = libraries[id]?.matchCorrections ?? [:]
            values[copy.itemID] = group
            libraries[id]?.matchCorrections = values
            changed.insert(id)
        }
        indexFilms()
        for id in changed { saveLocalChoices(id) }
    }

    func preferred(_ film: Film) -> Film {
        guard matches.hasLinkedTitles else { return film }
        let options = matches.versions(of: film)
        guard options.count > 1 else { return film }
        let dated = options.compactMap { copy -> (Film, Date)? in
            guard let date = shelf(for: copy)?.viewingDates?[copy.itemID] else { return nil }
            return (copy, date)
        }
        return dated.max(by: { $0.1 < $1.1 })?.0 ?? film
    }

    func unique(_ titles: [Catalogue.Title]) -> [Catalogue.Title] {
        let catalogue = catalogue
        return matches.unique(titles).map { title in
            let copy = preferred(title.suggested)
            return catalogue.title(for: copy) ?? title
        }
    }

    var nextUp: [Film] {
        var seen = Set<String>()
        return catalogue.nextUp.filter { !isDismissed($0) && seen.insert(matches.group(for: $0)).inserted }
    }

    private func saveLocalChoices(_ id: UUID) {
        Task {
            do { try await persist(id) } catch { if connections[id] != nil { failures[id] = .keychain } }
        }
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var recentlyWatched = [Film]()

    private func indexHistory() {
        let events: [(Date, Film)] = visibleServers.flatMap { account in
            (libraries[account.id]?.viewingDates ?? [:]).compactMap { item, date in
                index.film(account.mediaID(item)).map { (date, $0) }
            }
        }
        recentlyWatched = events.sorted { $0.0 > $1.0 }.prefix(50).map(\.1)
    }

    func traktTitle(_ film: Film) -> TraktTitle? {
        guard trakt.linked, !selectingProfile, !switching else { return nil }
        if let account = account(for: film) {
            guard !isTemporary(account.id), failures[account.id] != .rejected,
                let providers = shelf(for: film)?.metadata?[film.titleItemID]?.providerIDs else { return nil }
            return TraktTitle(film: film, providers: providers)
        }
        // Episode NFO IDs can refer to the episode itself. Only use a
        // confirmed series match when resolving episode coordinates.
        guard let location = fileLibraries.first(where: { film.id == $0.id.uuidString + "/" + film.itemID }),
              let video = location.index.videos.first(where: { $0.id == film.itemID }) else { return nil }
        let match = location.index.choices[video.id]?.match
        return TraktTitle(film: film, providers: film.isEpisode ? [:] : video.identifiers,
            local: true, match: match?.kind == (film.isEpisode ? .tv : .movie) ? match : nil)
    }

    func recordViewing(_ film: Film) {
        guard let id = account(for: film)?.id else { return }
        libraries[id]?.recordViewing(film)
        indexHistory()
        saveLocalChoices(id)
    }

    func rememberSpeed(_ film: Film, rate: Double) {
        guard let id = account(for: film)?.id, let shelf = libraries[id], film.seriesID != nil,
            shelf.speed(for: film) != rate else { return }
        libraries[id]?.setSpeed(rate, for: film)
        saveLocalChoices(id)
    }

    func rememberAudioDelay(_ ticket: Ticket, value: Int) {
        guard let id = account(for: ticket.item)?.id else { return }
        libraries[id]?.setAudioDelay(value, for: ticket)
        saveLocalChoices(id)
    }

    func rememberDelay(_ ticket: Ticket, value: Int) {
        guard let id = account(for: ticket.item)?.id else { return }
        libraries[id]?.setSubtitleDelay(value, for: ticket)
        saveLocalChoices(id)
    }

    var continueWatching: [Film] {
        var seen = Set<String>()
        return resumed.filter { seen.insert(matches.group(for: $0)).inserted }
    }

    var featuredFilm: Film? {
        if let first = resumed.first ?? nextUp.first { return first }
        let library = catalogue
        for titles in [library.recentlyAdded, library.movies, library.shows] {
            if let title = titles.first(where: { !isDismissed($0.suggested) }) { return title.suggested }
        }
        return nil
    }

    var watchlist: [Catalogue.Title] {
        guard !index.saved.isEmpty, journals.values.contains(where: { !$0.positions.isEmpty }) else { return index.saved }
        let adjusted = catalogue
        return index.saved.map { adjusted.title(for: $0.artwork) ?? $0 }
    }

    func updateHome() async {
        let tasks = servers.compactMap { account -> Task<Void, Never>? in
            if let last = updatedHome[account.id], last.shelf == libraries[account.id]?.updated,
                (0..<60).contains(Date().timeIntervalSince(last.read)) { return nil }
            return Task { await updateHome(for: account) }
        }
        for task in tasks { await task.value }
    }

    func updateHome(for account: Account) async {
        guard account.source != .plex else { return }
        let id = account.id
        guard connections[id] == account, failures[id] == nil, updatingHome.insert(id).inserted else { return }
        defer { updatingHome.remove(id) }
        let client = Jellyfin(account)
        let token = watchRevision[id]
        async let picks = try? client.nextEpisodes()
        async let favourites = try? client.savedTitles()
        let (next, saved) = await (picks, favourites)
        guard !Task.isCancelled, connections[id] == account, var shelf = libraries[id] else { return }
        if next != nil, saved != nil { updatedHome[id] = (shelf.updated, .now) }
        if let next { shelf.nextIDs = next }
        if let saved, token == watchRevision[id], !saving.contains(where: { account.owns($0) }) { shelf.savedTitles = saved }
        guard shelf.nextIDs != libraries[id]?.nextIDs || shelf.savedTitles != libraries[id]?.savedTitles else { return }
        libraries[id] = shelf
        await rebuildFilms()
        guard connections[id] == account, libraries[id]?.accessRevoked != true else { return }
        preloadArtwork(account)
        try? await persist(id)
    }

    func cachedMembers(_ folder: MediaCollection) -> Set<String>? {
        guard let id = folder.owner, let account = connections[id],
            let cached = libraries[id]?.membership?[folder.serverID] else { return nil }
        return Set(cached.map(account.mediaID))
    }

    func members(of folder: MediaCollection) async throws -> Set<String> {
        guard let id = folder.owner, let account = connections[id] else { throw PlaybackIssue.offline }
        let cached = cachedMembers(folder)
        if let cached, failures[id] != nil || account.source == .plex { return cached }
        do {
            let ids = try await Jellyfin(account).members(of: folder)
            guard connections[id] == account, !Task.isCancelled else { throw CancellationError() }
            if ids != libraries[id]?.membership?[folder.serverID] {
                var membership = libraries[id]?.membership ?? [:]
                membership[folder.serverID] = ids
                libraries[id]?.membership = membership
                try? await persist(id)
            }
            return Set(ids.map(account.mediaID))
        } catch {
            if let cached, connections[id] == account, !Task.isCancelled { return cached }
            throw error
        }
    }

    func toggleWatched(_ film: Film) async {
        guard let account = account(for: film), saving.insert(film.id).inserted else { return }
        defer { saving.remove(film.id) }
        guard journals[account.id]?.positions.contains(where: { $0.item == film.itemID }) != true else {
            actionError = "Sync the saved position on Home before changing watched status."
            return
        }
        let flag = film.played != true
        do {
            if account.source == .plex { try await PlexServer(account).mark(film, played: flag) }
            else { try await Jellyfin(account).mark(film, played: flag) }
            guard connections[account.id] == account, var shelf = libraries[account.id],
                let i = shelf.films.firstIndex(where: { $0.id == film.id })
            else { return }
            shelf.films[i].setWatched(flag)
            shelf.resumeIDs.removeAll { $0 == film.id }
            shelf.nextIDs?.removeAll { $0 == film.id }
            libraries[account.id] = shelf
            indexFilms()
            try await persist(account.id)
            await updateHome(for: account)
        } catch { if connections[account.id] != nil { actionError = error.localizedDescription } }
    }

    func toggleSaved(_ title: Catalogue.Title) async throws {
        guard let account = account(for: title.artwork),
            saving.insert(title.id).inserted
        else { return }
        defer { saving.remove(title.id) }
        let client = Jellyfin(account)
        let current: Set<String>
        if let cached = libraries[account.id]?.savedTitles {
            current = cached
        } else {
            current = account.source == .plex ? [] : try await client.savedTitles()
        }
        guard connections[account.id] == account else { return }
        let save = !(libraries[account.id]?.cloudSaved?[title.itemID] ?? current.contains(title.itemID))
        // Plex watchlist writes would require a separate cloud grant.
        if account.source != .plex && current.contains(title.itemID) != save { try await client.setFavourite(title.itemID, saved: save) }
        guard connections[account.id] == account else { return }
        watchRevision[account.id] = UUID()
        var ids = libraries[account.id]?.savedTitles ?? current
        if save { ids.insert(title.itemID) } else { ids.remove(title.itemID) }
        libraries[account.id]?.savedTitles = ids
        libraries[account.id]?.cloudSaved?[title.itemID] = nil
        indexFilms()
        try? await persist(account.id)
    }

    func requestLogin(for account: Account) {
        guard connections[account.id] == account else { return }
        revision[account.id] = nil
        busy.remove(account.id)
        revoke(account)
        Task { await saveRevocation(account) }
    }

    private func revoke(_ account: Account) {
        let id = account.id
        jellyfinUpdates.removeValue(forKey: id)?.stop()
        clearAlerts(id)
        #if !os(tvOS)
            for (key, task) in transfers where account.owns(key) { task.cancel() }
        #endif
        failures[id] = .rejected
        libraries[id]?.accessRevoked = true
        images.removeValue(forKey: id)?.close()
        if account.source.isMediaServer { indexFilms() }
    }

    private func saveRevocation(_ account: Account) async {
        if !account.source.isMediaServer { await reindex(account.source) }
        guard connections[account.id] == account else { return }
        do { try await persist(account.id) } catch { actionError = error.localizedDescription }
    }

    func rename(_ account: Account, to name: String) async throws {
        guard connections[account.id] == account else { throw PlaybackIssue.missing }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = label.isEmpty ? nil : String(label.prefix(80))
        if !temporary.contains(account.id) { try await vault.rename(connection: account.id, to: value) }
        connections[account.id]?.name = value
    }

    func renew(password: String, for account: Account? = nil) async throws {
        guard let old = account ?? servers.first else { throw PlaybackIssue.rejected }
        let input = try Account(source: old.source, address: old.address.absoluteString, username: old.username,
            secret: password, id: old.scope.connectionID, profileID: old.profileID, name: old.name)
        try await connect(input, remember: !temporary.contains(old.id), renewing: old)
    }

    func connect(_ input: Account, remember: Bool, renewing old: Account? = nil, replacing previous: Account? = nil,
        xtreamLoad: XtreamLoad? = nil) async throws {
        try await connect(remember: remember, replacing: old ?? previous, requireSame: old != nil, xtreamLoad: xtreamLoad) {
            input.source.isMediaServer ? try await Jellyfin(input).login() : input
        }
    }

    func connect(_ server: PlexPairing.Server, pairing: PlexPairing, remember: Bool, renewing old: Account?,
                 switchProfile: Bool) async throws {
        let scope = profile.scopeID
        let save = old.map { !temporary.contains($0.id) } ?? remember
        try await connect(remember: save, replacing: old, requireSame: old != nil && !switchProfile) {
            let account = try await pairing.login(server, profile: scope, previous: switchProfile ? nil : old)
            if switchProfile, let old, !account.isOtherPlexProfile(of: old) { throw PlaybackIssue.rejected }
            return account
        }
    }

    func connect(_ server: EmbyConnect.Server, remember: Bool, renewing old: Account?) async throws {
        let save = old.map { !temporary.contains($0.id) } ?? remember
        let scope = profile.scopeID
        try await connect(remember: save, replacing: old, requireSame: old != nil) {
            try await EmbyConnect().login(server, profile: scope, previous: old)
        }
    }

    func connect(_ code: Jellyfin.QuickConnect, remember: Bool, renewing old: Account?, name: String? = nil) async throws {
        let save = old.map { !temporary.contains($0.id) } ?? remember
        try await connect(remember: save, replacing: old, requireSame: old != nil) {
            var account = try await code.login()
            account.name = old?.name ?? name
            return account
        }
    }

    private func connect(
        remember: Bool, replacing old: Account?, requireSame: Bool,
        xtreamLoad: XtreamLoad? = nil, authenticate: () async throws -> Account
    ) async throws {
        guard !switching, !selectingProfile else { throw PlaybackIssue.busy }
        let request = UUID()
        let slot = old?.id ?? UUID()
        if let old {
            guard connections[slot] == old, !editing.contains(slot) else { throw PlaybackIssue.busy }
        }
        revision[slot] = request
        busy.insert(slot)
        defer { if revision[slot] == request { busy.remove(slot); revision[slot] = nil } }
        let input = try await authenticate()
        let account = try input.retainingLiveIdentity(of: old)
        let id = account.id
        let source = account.source
        do {
            try Task.checkCancellation()
            guard account.profileID == profile.scopeID, connections[input.id] == nil || old?.id == input.id else {
                throw PlaybackIssue.rejected
            }
            let same = old?.canRenew(with: account) == true
            guard !requireSame || same, old == nil || source == old?.source else { throw PlaybackIssue.rejected }
            var shelf = try await load(account, xtreamLoad: xtreamLoad)
            try Task.checkCancellation()
            guard revision[slot] == request, connections[slot] == old else { throw CancellationError() }
            if same, let previous = libraries[slot] { shelf.inheritChoices(from: previous, account: account) }
            editing.insert(slot)
            defer { editing.remove(slot) }
            #if !os(tvOS)
                await stopTransfers(slot)
            #endif
            let replacement = temporary.contains(slot) ? nil : old?.id
            if source.isMediaServer {
                journals[id] = try await ProgressJournal.connect(
                    account, shelf: shelf, vault: vault, remember: remember, replacing: journals[slot])
            } else if remember {
                try await vault.save(account, shelf: shelf, replacing: replacement)
            } else if let replacement {
                try await vault.remove(connection: replacement)
            }
            if let old {
                if old.id != id { forget(old.id) }
                if source.isMediaServer, old.id != id { Task { try? await Jellyfin(old).logout() } }
            }
            if remember { temporary.remove(id) } else { temporary.insert(id) }
            jellyfinUpdates.removeValue(forKey: id)?.stop()
            connections[id] = account
            libraries[id] = shelf
            if !source.isMediaServer, let old {
                // Remembering the same account can change without altering any live setting.
                if old.id == id { persistLivePreferences() }
                else { pruneLive() }
            }
            initialErrors[source] = nil
            failures[id] = nil
            await reindex(source)
            guard connections[id] == account else { return }
            if source.isMediaServer { startArtwork(account) }
            observeJellyfin(account)
            preloadLibrary(account)
            if journals[id]?.needsRetry == true {
                Task { await refresh(connection: id, resumeOnly: true) }
            }
        } catch {
            if source.isMediaServer { Task { try? await Jellyfin(account).logout() } }
            throw error
        }
    }

    private func load(_ account: Account, xtreamLoad: XtreamLoad?) async throws -> Shelf {
        if let xtreamLoad, account.source == .xtream {
            return try await IPTV(account).load { step in await xtreamLoad.update(step) }
        }
        if account.source == .plex { return try await PlexServer(account).library() }
        let provider: any CatalogueProvider = account.source.isMediaServer
            ? Jellyfin(account, metadataLanguage: presentation.language) : IPTV(account)
        return try await provider.library()
    }

    func setServerForeground(_ active: Bool) {
        serverForeground = active
        if active {
            if restored { for account in visible(.jellyfin) { observeJellyfin(account) } }
        } else {
            stopJellyfinUpdates()
        }
    }

    private func stopJellyfinUpdates() {
        for store in images.values { store.pausePreload() }
        for observer in jellyfinUpdates.values { observer.stop() }
        jellyfinUpdates.removeAll()
    }

    private func observeJellyfin(_ account: Account) {
        let id = account.id
        guard account.source == .jellyfin, serverForeground, restored, jellyfinUpdates[id] == nil,
            failures[id] != .rejected, failures[id] != .keychain else { return }
        jellyfinUpdates[id] = JellyfinUpdates(account: account) { [weak self] trigger in
            guard let self else { return }
            // A change can arrive while a manual or startup read is paging.
            // Never drop that signal or replace the read already in flight.
            while busy.contains(id) {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            guard !Task.isCancelled, serverForeground, restored, failures[id] != .rejected else { return }
            await refresh(connection: id, automatic: trigger)
        }
    }

    func refreshOnReturn(resumeOtherServers: Bool) {
        #if !os(tvOS)
            Task { await checkDownloads() }
        #endif
        for account in visibleServers where !busy.contains(account.id) {
            if account.source == .jellyfin {
                jellyfinUpdates[account.id]?.request(.activation)
            } else if resumeOtherServers {
                Task { await refresh(connection: account.id, resumeOnly: true) }
            }
        }
    }

    func refreshServers(resumeOnly: Bool = false) async {
        let tasks = servers.map { account in
            Task { await refresh(connection: account.id, resumeOnly: resumeOnly) }
        }
        for task in tasks { await task.value }
    }

    func refresh(_ source: Source, resumeOnly: Bool = false, stopped: String? = nil) async {
        let tasks = list(source).map { account in
            Task { await refresh(connection: account.id, resumeOnly: resumeOnly, stopped: stopped) }
        }
        for task in tasks { await task.value }
    }

    func refresh(connection id: UUID, resumeOnly: Bool = false, stopped: String? = nil, guideOnly: Bool = false,
        automatic: JellyfinUpdates.Trigger? = nil) async {
        guard let account = connections[id], !busy.contains(id) else { return }
        if account.usesEmbyConnect && failures[id] != nil && failures[id] != .rejected && !resumeOnly {
            await restoreEmby(account)
            return
        }
        let source = account.source
        let request = UUID()
        revision[id] = request
        busy.insert(id)
        defer {
            if source == .xtream { xtreamLoads[request] = nil }
            if revision[id] == request { busy.remove(id) }
        }
        do {
            if source.isMediaServer {
                try await journals[id]?.retryPending()
                guard revision[id] == request else { return }
            }
            let canRetry: @MainActor @Sendable () -> Bool = {
                self.serverForeground && self.revision[id] == request
            }
            var progressOnly = resumeOnly
            if let automatic, automatic != .change, source == .jellyfin, let snapshot = libraries[id],
                !snapshot.films.isEmpty, failures[id] == nil {
                let client = Jellyfin(account)
                let changed = try await CatalogueReads.refresh(account, whileCurrent: canRetry) {
                    try await client.hasNewItems(comparedTo: snapshot)
                }
                try Task.checkCancellation()
                guard revision[id] == request else { return }
                if !changed && automatic == .poll {
                    preloadLibrary(account)
                    return
                }
                progressOnly = !changed
            }
            var shelf: Shelf
            var refreshedGuide = false
            if guideOnly, let snapshot = libraries[id],
                let result = try await CatalogueReads.$accountID.withValue(id, operation: {
                    try await IPTV(account).refreshGuide(snapshot)
                })
            {
                try Task.checkCancellation()
                guard revision[id] == request else { return }
                guard result.changed else {
                    // Retain edits made while XMLTV was in flight. A timing
                    // change alone needs neither a full index nor a disk write.
                    libraries[id]?.adoptGuideTiming(from: result.shelf)
                    return
                }
                refreshedGuide = true
                shelf = result.shelf
            } else if progressOnly, source == .plex, let snapshot = libraries[id],
                let changes = try await CatalogueReads.refresh(account, whileCurrent: canRetry, operation: {
                    try await PlexServer(account).resumeChanges(for: snapshot, stopped: stopped)
                })
            {
                try Task.checkCancellation()
                guard revision[id] == request, var current = libraries[id] else { return }
                let pending = journals[id]?.protectedItems ?? []
                guard current.applyPlexResume(changes, protecting: pending) else {
                    failures[id] = nil
                    return
                }
                shelf = current
            } else if progressOnly, source.isMediaServer, source != .plex, var current = libraries[id], !current.films.isEmpty {
                let changed = try await CatalogueReads.refresh(account, whileCurrent: canRetry) {
                    try await Jellyfin(account, metadataLanguage: presentation.language).refreshResume(&current, stopped: stopped)
                }
                try Task.checkCancellation()
                guard revision[id] == request else { return }
                if !changed, current.accessRevoked != true {
                    failures[id] = nil
                    if automatic != nil { preloadLibrary(account) }
                    return
                }
                shelf = current
            } else {
                // Keep cached stations usable during normal background refreshes.
                let progress = source == .xtream && libraries[id]?.channels.isEmpty != false ? XtreamLoad() : nil
                if let progress { xtreamLoads[request] = progress }
                shelf = try await CatalogueReads.refresh(account, whileCurrent: canRetry) {
                    try await load(account, xtreamLoad: progress)
                }
                if source == .plex, revision[id] == request, let old = libraries[id] {
                    shelf.keepPlexProgress(from: old, protecting: journals[id]?.protectedItems ?? [])
                }
            }
            try Task.checkCancellation()
            guard revision[id] == request else { return }
            shelf.accessRevoked = nil
            if !source.isMediaServer, !refreshedGuide, let previous = libraries[id] {
                shelf.keepAvailableListings(from: previous)
            }
            if source.isMediaServer, let old = libraries[id] {
                if source == .jellyfin, automatic != nil {
                    shelf.keepJellyfinProgress(from: old, protecting: journals[id]?.protectedItems ?? [])
                }
                shelf.metadata = shelf.metadata ?? old.metadata
                shelf.folders = shelf.folders ?? old.folders
                shelf.boxSets = shelf.boxSets ?? old.boxSets
                shelf.membership = shelf.membership ?? old.membership
            }
            if let previous = libraries[id] { shelf.inheritChoices(from: previous, account: account) }
            libraries[id] = shelf
            if source.isMediaServer { await rebuildFilms() } else { await reindex(source) }
            guard revision[id] == request else { return }
            if source.isMediaServer {
                if images[id] == nil { startArtwork(account) } else { preloadArtwork(account) }
            }
            failures[id] = nil
            observeJellyfin(account)
            if !progressOnly || automatic != nil { preloadLibrary(account) }
            #if !os(tvOS)
                if !progressOnly { reconcileAlerts(id) }
            #endif
            try await persist(id)
        } catch {
            guard revision[id] == request, !Task.isCancelled, !(error is CancellationError) else { return }
            let issue = error as? PlaybackIssue ?? .invalidData
            // A suspended request is not evidence that the cached server is
            // down. Activation already schedules a fresh progress check.
            if issue == .offline, source.isMediaServer, !serverForeground, libraries[id] != nil { return }
            if issue == .rejected {
                revoke(account)
                await saveRevocation(account)
            } else if libraries[id]?.accessRevoked != true {
                failures[id] = issue
            }
        }
    }

    func refreshDueGuides(at now: Date = Date()) async {
        let tasks = ordered.filter { account in
            guard !account.source.isMediaServer, failures[account.id] == nil,
                let after = libraries[account.id]?.guideRefreshAfter else { return false }
            return after <= now
        }.map { account in Task { await refresh(connection: account.id, guideOnly: true) } }
        for task in tasks { await task.value }
    }

    func resolve(_ position: PendingPosition, preferLocal: Bool) async {
        let id = position.accountID
        guard let history = journals[id], !busy.contains(id), resolvingIDs.insert(id).inserted else { return }
        defer { resolvingIDs.remove(id) }
        do {
            try await history.resolve(position, preferLocal: preferLocal)
            if journals[id] === history { await refresh(connection: id, resumeOnly: true) }
        } catch {
            if journals[id] === history { failures[id] = error as? PlaybackIssue ?? .offline }
        }
    }

    func preferences(for film: Film) -> TrackPreference? {
        guard film.position == 0, let series = film.seriesID else { return nil }
        return shelf(for: film)?.languages?[series]
    }

    func rememberVersion(_ ticket: Ticket) {
        guard let id = account(for: ticket.item)?.id,
            libraries[id]?.selectedVersions?[ticket.item.itemID] != ticket.mediaSource else { return }
        var values = libraries[id]?.selectedVersions ?? [:]
        values[ticket.item.itemID] = ticket.mediaSource
        libraries[id]?.selectedVersions = values
        saveLocalChoices(id)
    }

    func remember(_ ticket: Ticket, changedAudio: Bool) {
        if ticket.url.isFileURL, let id = account(for: ticket.item)?.id {
            libraries[id]?.downloads?[ticket.item.itemID]?.audioIndex = ticket.audioIndex
            libraries[id]?.downloads?[ticket.item.itemID]?.captionIndex = ticket.captionIndex
            saveLocalChoices(id)
        }
        guard let account = account(for: ticket.item) else { return }
        let id = account.id
        if changedAudio, account.source == .jellyfin, !ticket.url.isFileURL {
            var choices = libraries[id]?.selectedAudio ?? [:]
            choices[ticket.item.itemID] = SavedAudioTrack(ticket)
            libraries[id]?.selectedAudio = choices.isEmpty ? nil : choices
            if ticket.item.seriesID == nil { saveLocalChoices(id) }
        }
        guard let series = ticket.item.seriesID else { return }
        var values = libraries[id]?.languages ?? [:]
        values[series] = ticket.selection
        libraries[id]?.languages = values
        saveLocalChoices(id)
    }

    private func persist(_ id: UUID) async throws {
        if let account = connections[id], let shelf = libraries[id], !temporary.contains(id) {
            try await vault.update(account, shelf: shelf)
        }
    }

    func endTemporarySessions() async {
        stopJellyfinUpdates()
        await trakt.flush()
        #if !os(tvOS)
            await stopTransfers()
            downloadErrors = [:]
        #endif
        await liveWrite?.value
        await flushFiles()
        for account in servers where temporary.contains(account.id) { try? await Jellyfin(account).logout() }
    }

    private func forget(_ id: UUID) {
        jellyfinUpdates.removeValue(forKey: id)?.stop()
        clearAlerts(id)
        revision[id] = nil
        busy.remove(id)
        images.removeValue(forKey: id)?.close()
        journals.removeValue(forKey: id)?.disconnect()
        connections[id] = nil
        temporary.remove(id)
        libraries[id] = nil
        updatedHome[id] = nil
        failures[id] = nil
        watchRevision[id] = nil
    }

    func disconnect(_ source: Source) async {
        let matches = list(source)
        guard matches.count == 1, let account = matches.first else { return }
        await disconnect(connection: account.id)
    }

    func disconnect(connection id: UUID) async {
        guard let old = connections[id], editing.insert(id).inserted else { return }
        #if !os(tvOS)
            await stopTransfers(id)
        #endif
        defer { editing.remove(id) }
        revision[id] = nil
        busy.insert(id)
        do {
            if !temporary.contains(id) { try await vault.remove(connection: id) }
            forget(id)
            if !old.source.isMediaServer { pruneLive(); await liveWrite?.value }
            await reindex(old.source)
            if old.source.isMediaServer { try? await Jellyfin(old).logout() }
        } catch {
            busy.remove(id)
            failures[id] = .keychain
        }
    }

    private func clearAlerts(_ id: UUID) {
        #if !os(tvOS)
            guard let shelf = libraries[id] else { return }
            let ids = (shelf.reminders ?? []).map(\.id) + (shelf.followedShows ?? [:]).values.map(\.id)
            cancelAlerts(ids)
        #endif
    }

    #if !os(tvOS)
        private func cancelAlerts(_ ids: [UUID]) {
            guard !ids.isEmpty else { return }
            let center = UNUserNotificationCenter.current()
            let names = ids.map(\.uuidString)
            center.removePendingNotificationRequests(withIdentifiers: names)
            center.removeDeliveredNotifications(withIdentifiers: names)
        }

        #if KATER_IOS15
        var notificationText: (String) -> String = { $0 }
        #else
        @ObservationIgnored var notificationText: (String) -> String = { $0 }
        #endif

        private func schedule(_ key: UUID, for id: UUID, at date: Date? = nil) {
            let content = UNMutableNotificationContent()
            content.title = "Kater"
            content.body = date == nil ? notificationText("New episodes are available.")
                : notificationText("A favourite programme is starting.")
            let trigger = date.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false) }
            let request = UNNotificationRequest(identifier: key.uuidString, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request) { [weak self] error in
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    let shelf = self.libraries[id]
                    let active = shelf?.accessRevoked != true && (shelf?.reminders?.contains { $0.id == key && $0.start == date } == true
                        || shelf?.followedShows?.values.contains { $0.id == key } == true)
                    if !active { self.cancelAlerts([key]) }
                    else if failed { self.actionError = "Couldn’t schedule a notification." }
                }
            }
        }

        private func permission() async -> Bool {
            if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true { return true }
            actionError = "Allow notifications in System Settings to receive alerts."
            return false
        }

        func follow(_ film: Film) async {
            guard let account = account(for: film), let series = film.seriesID, !isTemporary(account.id) else { return }
            let id = account.id
            if let old = libraries[id]?.followedShows?.removeValue(forKey: series) {
                cancelAlerts([old.id])
            } else {
                guard await permission(), self.account(for: film) == account, let shelf = libraries[id] else { return }
                var follows = shelf.followedShows ?? [:]
                follows[series] = EpisodeFollow(series: series, films: shelf.films)
                libraries[id]?.followedShows = follows
            }
            saveLocalChoices(id)
        }

        func reminder(_ channel: Channel, _ show: Programme) -> ProgrammeReminder? {
            guard let account = account(for: channel) else { return nil }
            return libraries[account.id]?.reminders?.first { $0.matches(channel: channel.id, show: show) }
        }

        func toggleReminder(_ channel: Channel, _ show: Programme) async {
            guard let account = account(for: channel), !isTemporary(account.id) else { return }
            let id = account.id
            if let old = reminder(channel, show) {
                libraries[id]?.reminders?.removeAll { $0.id == old.id }
                cancelAlerts([old.id])
            } else {
                guard await permission(), self.account(for: channel) == account, reminder(channel, show) == nil,
                    show.start > .now, libraries[id]?.channels.first(where: { $0.id == channel.id })?.programmes.contains(show) == true
                else { return }
                let reminder = ProgrammeReminder(channel: channel.id, show: show)
                libraries[id]?.reminders = (libraries[id]?.reminders ?? []) + [reminder]
                schedule(reminder.id, for: id, at: show.start)
            }
            saveLocalChoices(id)
        }

        private func reconcileAlerts(_ id: UUID) {
            guard var shelf = libraries[id], !isTemporary(id) else { return }
            if var follows = shelf.followedShows, !follows.isEmpty {
                for series in Array(follows.keys) {
                    if let count = follows[series]?.discover(series: series, films: shelf.films), count > 0,
                        let key = follows[series]?.id { schedule(key, for: id) }
                }
                shelf.followedShows = follows
            }
            cancelAlerts(shelf.refreshReminders(now: .now))
            libraries[id] = shelf
            for event in shelf.reminders ?? [] where event.start > .now { schedule(event.id, for: id, at: event.start) }
        }
    #endif

    func isFavourite(_ channel: Channel) -> Bool {
        guard let id = account(for: channel)?.id else { return false }
        return libraries[id]?.favourites.contains(channel.id) == true
    }

    func toggle(_ channel: Channel) async {
        guard let account = account(for: channel) else { return }
        let id = account.id
        if isFavourite(channel) { libraries[id]?.favourites.remove(channel.id) }
        else { libraries[id]?.favourites.insert(channel.id) }
        guard !temporary.contains(id) else { return }
        do { try await vault.saveFavourites(libraries[id]?.favourites ?? [], for: account) } catch {
            if connections[id] != nil { failures[id] = .keychain }
        }
    }
}

private extension Shelf {
    mutating func inheritChoices(from old: Shelf, account: Account) {
        func remap(_ key: String) -> String {
            guard let slash = key.firstIndex(of: "/") else { return key }
            return account.mediaID(String(key[key.index(after: slash)...]))
        }
        favourites = Set(old.favourites.map(remap))
        languages = old.languages
        seriesSpeeds = old.seriesSpeeds
        downloads = old.downloads?.filter { account.owns($0.value.film.id) }
        groups = old.groups
        followedShows = old.followedShows
        reminders = old.reminders
        viewingDates = old.viewingDates
        matchCorrections = old.matchCorrections
        selectedVersions = old.selectedVersions
        selectedAudio = old.selectedAudio
        hiddenTitles = old.hiddenTitles
        dismissedTitles = old.dismissedTitles
        audioOffsets = old.audioOffsets
        subtitleOffsets = old.subtitleOffsets
        savedTitles = old.savedTitles
        cloudSaved = old.cloudSaved
        nextIDs = old.nextIDs?.map(remap)
    }
}

#if !KATER_IOS15
extension Library {
    func applyCloudLibrary(_ plan: CloudPlan, snapshot: CloudSnapshot) async throws {
        let original = live
        var next = original
        let owner = profile.id
        for (scope, id) in snapshot.matches {
            guard let account = connections[id], var shelf = libraries[id], !temporary.contains(id),
                shelf.accessRevoked != true, readyForCloud, profile.id == owner else { throw CloudFailure.changed }
            if account.source.isMediaServer {
                if plan.applyTitles(snapshot: snapshot, scope: scope, shelf: &shelf) {
                    libraries[id] = shelf
                    indexFilms()
                    try await vault.update(account, shelf: shelf)
                    guard profile.id == owner, readyForCloud else { throw CloudFailure.changed }
                }
            } else {
                let before = shelf.favourites
                plan.applyLive(snapshot: snapshot, scope: scope, stars: &shelf.favourites, live: &next)
                if shelf.favourites != before {
                    try await vault.saveFavourites(shelf.favourites, for: account)
                    guard profile.id == owner, readyForCloud, libraries[id]?.favourites == before else {
                        throw CloudFailure.changed
                    }
                    libraries[id]?.favourites = shelf.favourites
                }
            }
        }
        if next != original {
            let before = original
            await liveWrite?.value
            let saved = Set(ordered.filter { !$0.source.isMediaServer && !isTemporary($0.id) }.map(\.id))
            guard profile.id == owner, readyForCloud, before == live else { throw CloudFailure.changed }
            try await vault.saveLivePreferences(next.restricted(to: saved))
            guard profile.id == owner, readyForCloud, before == live else { throw CloudFailure.changed }
            updateLive { $0 = next }
        }
    }
}

extension Library {
    func applyCloudFiles(_ plan: CloudPlan, snapshot: CloudSnapshot, revision: UUID) async throws {
        guard !snapshot.folders.isEmpty else { return }
        guard fileRevision == revision else { throw CloudFailure.changed }
        let owner = profile.id
        var next = fileLibraries
        var changed = false
        for index in next.indices {
            if plan.applyPositions(snapshot: snapshot, folder: &next[index]) { changed = true }
        }
        guard changed else { return }
        await flushFiles()
        guard readyForCloud, profile.id == owner, fileRevision == revision else { throw CloudFailure.changed }
        try await vault.saveFileLibraries(next)
        guard readyForCloud, profile.id == owner, fileRevision == revision else { throw CloudFailure.changed }
        fileLibraries = next
    }
}
#endif
