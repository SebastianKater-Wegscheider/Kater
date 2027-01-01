// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import MediaCore
import SwiftUI

struct RequestProgress: View {
    let status: DroppedNeedle.Status
    var body: some View {
        Group {
            switch status {
            case .pending, .queued: Label("Requested", systemImage: "clock")
            case .awaitingApproval: Label("Pending approval", systemImage: "clock")
            case .downloading: Label("Being added", systemImage: "clock")
            case .cancelling: Label("Cancelling…", systemImage: "clock")
            case .cancelled: Label("Cancelled", systemImage: "xmark.circle")
            case .imported, .checking, .indexed: Label("Check Library", systemImage: "music.note.list")
            case .uncertain: Label("Status unknown", systemImage: "questionmark.circle")
            case .denied, .rejected: Label("Request declined", systemImage: "xmark.circle")
            case .limited: Label("Request limit reached", systemImage: "clock.badge.exclamationmark")
            case .failed: Label("Request failed", systemImage: "exclamationmark.triangle")
            case .incomplete: Label("Album incomplete", systemImage: "circle.lefthalf.filled")
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("catalogue.status")
    }
}

struct PersonalMusicActivity: View {
    let model: MusicDiscovery
    @Environment(\.scenePhase) private var scene

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: MusicLayout.gap) {
                if !model.ready {
                    Text("Return to Discover to reconnect the catalogue.")
                } else {
                    if model.activityError != nil {
                        Text("Couldn’t update your requests. Check again before sending another request.")
                    } else if !model.refreshed {
                        ProgressView("Checking requests…")
                    } else if model.activity.isEmpty {
                        ContentUnavailableView("No requests yet", systemImage: "clock")
                    }
                    ForEach(model.activity) { row in
                        CatalogueRow(model: model, hit: row.hit, playOnOpen: false)
                    }
                    Button("Check Status") { Task { await model.refresh() } }
                }
            }.padding(.horizontal, MusicLayout.inset).padding(.vertical, MusicLayout.gap)
        }
        .navigationTitle("My Requests")
        .musicInset()
        .task(id: scene) {
            guard scene == .active else { return }
            await model.refresh()
            await model.observeChanges()
        }
    }
}

struct CatalogueDestination: View {
    let model: MusicDiscovery
    let hit: MusicCatalogue.Hit
    var playOnOpen = true

    var body: some View {
        if !model.ready {
            ContentUnavailableView("Return to Discover to reconnect the catalogue.", systemImage: "person.crop.circle.badge.exclamationmark")
        } else if hit.kind == .artist {
            CatalogueArtist(model: model, hit: hit)
        } else {
            CatalogueDetail(model: model, initial: hit, playOnOpen: playOnOpen)
        }
    }
}

private struct CatalogueArtist: View {
    let model: MusicDiscovery
    let hit: MusicCatalogue.Hit
    @State private var albums: [MusicCatalogue.Hit] = []
    @State private var singles: [MusicCatalogue.Hit] = []
    @State private var offset = 0
    @State private var next: Int?
    @State private var completed: UUID?
    @State private var loading = true
    @State private var failed = false
    @State private var partial = false
    @State private var reload = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MusicLayout.gap) {
                if !hit.caption.isEmpty {
                    Text(verbatim: hit.caption).font(.headline).foregroundStyle(.secondary)
                }
                if hit.identity == nil {
                    ContentUnavailableView("Artist unavailable", systemImage: "person.crop.circle.badge.questionmark")
                } else {
                    if !albums.isEmpty { CatalogueShelf(model: model, title: "Albums", items: albums) }
                    if !singles.isEmpty { CatalogueShelf(model: model, title: "Singles & EPs", items: singles) }
                    if loading {
                        ProgressView("Searching…")
                    } else {
                        if failed || partial {
                            Text("Some results are still missing.").foregroundStyle(.secondary)
                            Button("Try Again") {
                                if !failed { offset = 0 }
                                reload = UUID()
                            }
                        } else if albums.isEmpty && singles.isEmpty {
                            ContentUnavailableView("No results", systemImage: "music.note")
                        }
                        if !failed, let next {
                            Button("Show More") {
                                offset = next
                                reload = UUID()
                            }.accessibilityIdentifier("catalogue.moreReleases")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MusicLayout.inset).padding(.vertical, MusicLayout.gap)
        }
        .navigationTitle(hit.title)
        .musicInset()
        .task(id: reload) { await load() }
    }

    private func load() async {
        guard completed != reload, hit.identity != nil, let client = model.client else { return }
        let start = offset
        loading = true
        do {
            let page = try await client.releases(by: hit, offset: start)
            guard !Task.isCancelled, model.client === client else { return }
            if start == 0 { albums = []; singles = []; partial = false }
            var known = Set((albums + singles).compactMap(\.identity))
            func new(_ release: MusicCatalogue.Hit) -> Bool {
                guard let id = release.identity else { return false }
                return known.insert(id).inserted
            }
            albums += page.albums.filter { new($0) }
            singles += page.singles.filter { new($0) }
            completed = reload
            next = page.nextOffset
            partial = partial || page.incomplete
            failed = false
        } catch {
            guard !Task.isCancelled, model.client === client else { return }
            failed = true
        }
        loading = false
    }
}

private struct AlbumPick: Identifiable {
    let index: Int
    let id = UUID()
}

private struct CatalogueTracklist: View {
    let model: MusicDiscovery
    let album: MusicCatalogue.Hit
    @Binding var rows: [DroppedNeedle.AlbumSong]?
    @Binding var selected: AlbumPick?
    let reader: ScrollViewProxy
    let choose: (Int) -> Void
    @State private var failed = false
    @State private var reload = UUID()

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if let rows, !rows.isEmpty {
                Text("Songs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, song in
                    if rows.last?.disc != rows.first?.disc, index == 0 || song.disc != rows[index - 1].disc {
                        Text("Disc \(song.disc)").font(.headline).accessibilityAddTraits(.isHeader)
                    }
                    if song.hit.identity != nil {
                        // Mount the task with its button even at the bottom of the viewport.
                        VStack(spacing: 12) {
                            Button { choose(index) } label: { label(song) }
                                #if !os(tvOS)
                                .buttonStyle(.plain)
                                #endif
                                .accessibilityIdentifier("catalogue.albumSong")
                            if let pick = selected, pick.index == index {
                                // A new tap, including on the same row, owns a new task.
                                // The album remains the sole navigation destination.
                                CatalogueDetail(model: model, initial: song.hit, playOnOpen: true,
                                                album: rows, pick: pick, selectionOwner: $selected,
                                                revealControls: { reader.scrollTo(pick.id) })
                                    .id(pick.id)
                            }
                        }
                    } else {
                        label(song).foregroundStyle(.secondary)
                    }
                }
            } else if failed {
                Text("Track list unavailable").foregroundStyle(.secondary)
                Button("Try Again") { reload = UUID() }
            } else if rows == nil {
                ProgressView("Searching…")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: reload) {
            guard rows == nil, let client = model.client else { return }
            failed = false
            do {
                let songs = try await client.tracks(on: album)
                guard !Task.isCancelled, model.client === client else { return }
                rows = songs
            } catch {
                if !Task.isCancelled && model.client === client { failed = true }
            }
        }
    }

    private func label(_ song: DroppedNeedle.AlbumSong) -> some View {
        HStack(spacing: 12) {
            Text(song.position, format: .number).monospacedDigit().foregroundStyle(.secondary)
            Text(verbatim: song.hit.title)
            Spacer()
            if let duration = song.hit.remoteTrack?.durationSeconds {
                Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                    .foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct CatalogueDetail: View {
    let model: MusicDiscovery
    let initial: MusicCatalogue.Hit
    let playOnOpen: Bool
    var album: [DroppedNeedle.AlbumSong] = []
    var pick: AlbumPick?
    var selectionOwner: Binding<AlbumPick?>?
    var revealControls: (() -> Void)?
    @State private var selectedRow: AlbumPick?
    @State private var streamError: MusicLibraryError?
    @State private var rows: [DroppedNeedle.AlbumSong]?
    @State private var opened = false
    @State private var intent: UUID?
    @State private var waiting: UUID?
    @State private var deadline: ContinuousClock.Instant?
    @State private var timedOut = false
    @State private var noStream = false
    @State private var preparingPlay = false
    @State private var streamed = false
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scene
    @State private var resolved: MusicCatalogue.Hit?
    @State private var selection: DroppedNeedle.Confirmation?
    @State private var checking = true
    @State private var cycle = UUID()
    @State private var matches: [MediaCore.MusicTrack] = []
    @State private var releases: [MusicAlbum] = []
    @State private var alternatives: [MusicAlbum] = []
    @State private var unavailable = false
    @State private var preparing = false
    @State private var problem = false

    private var isCurrent: Bool { pick?.id == selectionOwner?.wrappedValue?.id }

    private func finishRow() {
        if pick != nil && isCurrent { selectionOwner?.wrappedValue = nil }
    }

    private var hit: MusicCatalogue.Hit { resolved ?? initial }
    private var activity: DroppedNeedle.Activity? { model.status(hit) }
    private var music: MusicPlayback { library.music }
    private var accounts: MusicAccounts { music.accounts }
    private var sending: Bool { model.sending != nil && model.sending == DroppedNeedle.RequestID(hit) }
    private var libraries: [MusicConnection] {
        let current = accounts.connections.filter { $0.scope.profileID == library.profile.scopeID }
        return current.filter { $0 == model.preferred } + current.filter { $0 != model.preferred }
    }

    private var readers: [UUID] {
        libraries.map { accounts.client(for: $0.id)?.readerID ?? $0.id }
    }

    private var page: some View {
        ScrollViewReader { reader in
            ScrollView {
                #if os(tvOS)
                    HStack(alignment: .top, spacing: 90) {
                        cover.frame(width: 472)
                        actions.frame(maxWidth: 850, alignment: .leading)
                    }.padding(.vertical, 64)
                    songs(reader).frame(maxWidth: 1300)
                #else
                    VStack(spacing: 28) {
                        cover.frame(maxWidth: 235)
                        actions
                        songs(reader)
                    }.frame(maxWidth: 560).padding(.horizontal, 22).padding(.vertical, 28)
                #endif
            }
        }
        .musicInset()
    }

    var body: some View {
        Group {
            if pick == nil { page }
            else {
                controls
                    // Reveal recovery only when it is needed. A successful tap
                    // should never move the track list.
                    .onChange(of: !checking && !preparingPlay && intent == nil) { _, show in
                        if show && isCurrent { revealControls?() }
                    }
            }
        }
        #if os(tvOS)
        .fullScreenCover(item: $selection) { item in
            RequestConfirmation(model: model, item: item, wait: waitForImport)
        }
        #else
        .sheet(item: $selection) { item in
            RequestConfirmation(model: model, item: item, wait: waitForImport)
        }
        #endif
        .task(id: scene) {
            // The album owns the activity stream for all of its rows.
            guard pick == nil, scene == .active else { return }
            await model.refresh()
            await model.observeChanges()
        }
        .task(id: cycle) {
            if !opened {
                opened = true
                if playOnOpen, initial.kind == .track, initial.identity != nil { intent = music.command }
            }
            await checkLibrary()
            guard !Task.isCancelled, canStart else { return }
            await playSelection()
        }
        .task(id: waiting) {
            guard let waiting, let deadline else { return }
            while self.waiting == waiting && !Task.isCancelled {
                if ContinuousClock.now >= deadline {
                    timedOut = true
                    stopWaiting()
                    return
                }
                do { try await Task.sleep(until: min(deadline, .now + .seconds(5)), clock: .continuous) }
                catch { return }
                if self.waiting == waiting, !sending, ContinuousClock.now < deadline {
                    await model.refresh()
                }
            }
        }
        .onChange(of: model.sending) {
            guard let waiting, !sending else { return }
            if model.accepted == waiting { cycle = UUID() }
            else { stopWaiting() }
        }
        .onChange(of: music.command) { if intent != nil { stopWaiting() } }
        .onDisappear { if selection == nil { stopWaiting() } }
        .onChange(of: rows?.first?.hit.remoteTrack) {
            if !checking, !preparingPlay, releases.isEmpty { cycle = UUID() }
        }
        .onChange(of: readers) {
            stopWaiting()
            matches = []
            releases = []
            alternatives = []
            selection = nil
            cycle = UUID()
        }
        .onChange(of: model.revision) {
            if waiting != nil, !sending, activity?.status.allowsPlaybackWait != true {
                stopWaiting()
            }
            if !checking, !preparingPlay, matches.isEmpty && releases.isEmpty, let row = activity,
               (waiting != nil && !sending) || [.imported, .checking, .indexed, .uncertain].contains(row.status) {
                cycle = UUID()
            }
        }
        .onChange(of: scene) {
            if scene == .active { cycle = UUID() }
            else if scene == .background { stopWaiting() }
        }
    }

    @ViewBuilder private func songs(_ reader: ScrollViewProxy) -> some View {
        if initial.kind == .album, initial.identity != nil {
            CatalogueTracklist(model: model, album: initial, rows: $rows, selected: $selectedRow, reader: reader) { index in
                stopWaiting()
                noStream = false
                selectedRow = AlbumPick(index: index)
            }
                .modifier(PrepareRecordings(model: model, songs: intent == nil && selectedRow == nil ? rows?.prefix(2).map(\.hit) ?? [] : []))
        }
    }

    private var cover: some View {
        CatalogueArtwork(model: model, hit: hit)
            .shadow(color: .black.opacity(0.13), radius: 12, y: 6)
    }

    private var actions: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text(verbatim: hit.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                if !hit.caption.isEmpty { Text(verbatim: hit.caption).font(.headline) }
                Text(verbatim: model.source.name).font(.callout).foregroundStyle(.secondary)
            }
            controls
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var controls: some View {
        VStack(spacing: pick == nil ? 22 : 12) {
            if waiting != nil {
                ProgressView("Waiting for playback…")
                Text("Up to 2 minutes on this page.")
                Text("Your request stays active.").foregroundStyle(.secondary)
                Button("Stop Waiting", action: stopWaiting)
                    .accessibilityIdentifier("catalogue.stopWaiting")
            } else if sending {
                ProgressView("Sending request…")
            } else if checking || preparingPlay {
                ProgressView("Checking library…")
                if intent != nil {
                    Button("Cancel") {
                        stopWaiting()
                        finishRow()
                    }
                }
            } else if !matches.isEmpty || !releases.isEmpty {
                playback
            } else {
                if timedOut { Text("Not ready after 2 minutes.") }
                if noStream {
                    if let streamError {
                        Text(streamError.explanation).foregroundStyle(.secondary)
                    } else {
                        Text("No stream available.").foregroundStyle(.secondary)
                    }
                    Button("Try Again", action: retryPlay).accessibilityIdentifier("catalogue.retryPlay")
                } else if initial.kind == .album, rows?.first?.hit.identity != nil {
                    playAlbum
                } else if streamed {
                    Button(action: retryPlay) { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("catalogue.play")
                }
                requestActions
            }
            if !alternatives.isEmpty {
                Text("Other editions in your library").font(.headline)
                ForEach(alternatives) { album in
                    NavigationLink { MusicDetail(item: .album(album)) } label: {
                        Text(verbatim: [album.name, album.year.map(String.init), name(album.id)].compactMap { $0 }.joined(separator: " · "))
                    }
                }
            }
            if waiting == nil && !checking && !preparingPlay && !sending && matches.isEmpty && releases.isEmpty &&
                (pick == nil || activity != nil || problem || model.activityError != nil) {
                Button("Check Status") {
                    Task {
                        await model.refresh()
                        problem = false
                        cycle = UUID()
                    }
                }.accessibilityIdentifier("catalogue.refresh")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func name(_ id: MusicID) -> String {
        libraries.first { $0.scope == id.scope }?.name ?? ""
    }

    @ViewBuilder private var playback: some View {
        ForEach(matches) { track in
            VStack(spacing: 7) {
                if track.id.scope != model.source.scope || matches.count > 1 {
                    Text(verbatim: name(track.id)).foregroundStyle(.secondary)
                }
                Button {
                    start(track)
                } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("catalogue.play")
            }
        }
        if releases.count == 1 { playAlbum }
        ForEach(releases) { album in
            if album.id.scope != model.source.scope || releases.count > 1 {
                Text(verbatim: name(album.id)).foregroundStyle(.secondary)
            }
            NavigationLink { MusicDetail(item: .album(album)) } label: {
                Label("Open Album", systemImage: "square.stack")
            }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("catalogue.album")
        }
    }

    private var playAlbum: some View {
        Button(action: retryPlay) { Label("Play Album", systemImage: "play.fill") }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("catalogue.playAlbum")
    }

    private func retryPlay() {
        selectedRow = nil
        streamError = nil
        noStream = false
        intent = music.command
        cycle = UUID()
    }

    private func waitForImport(_ item: DroppedNeedle.Confirmation) {
        intent = music.command
        timedOut = false
        noStream = false
        deadline = .now + .seconds(120)
        waiting = item.id
    }

    private func stopWaiting() {
        guard intent != nil else { return }
        cycle = UUID()
        clearIntent()
    }

    private func clearIntent() {
        intent = nil
        waiting = nil
        deadline = nil
        preparingPlay = false
    }

    private var canStart: Bool {
        guard isCurrent, intent == music.command, model.ready, scene == .active, !library.selectingProfile,
              libraries.contains(model.source), accounts.selected == model.preferred else { return false }
        guard let waiting else { return true }
        return !sending && model.refreshed && waiting == model.accepted && activity?.status.allowsPlaybackWait == true
            && deadline.map { ContinuousClock.now < $0 } == true
    }

    private func start(_ track: MediaCore.MusicTrack) {
        guard isCurrent else { return }
        finishRow()
        music.start([track], at: 0, collection: nil)
        music.loadAlbumContext(for: track, hit: hit, via: model)
    }

    private func playSelection() async {
        let version = cycle
        let expected = readers
        func valid() -> Bool { !Task.isCancelled && cycle == version && readers == expected && canStart }
        preparingPlay = true
        defer { if cycle == version { preparingPlay = false } }
        if matches.count == 1, let track = matches.first {
            // Let the first song start without waiting for album metadata.
            clearIntent()
            start(track)
            return
        }
        if releases.count == 1, let release = releases.first, let client = accounts.client(for: release.id.scope.id) {
            let songs = try? await client.tracks(in: release.id)
            guard valid() else { return }
            guard let songs, !songs.isEmpty else { clearIntent(); noStream = true; return }
            clearIntent()
            music.start(songs, at: 0, collection: .album(release))
            return
        }
        // Never pick between competing matches or turn a wait into a
        // request for a provider stream. Wait only for this account's import.
        guard matches.isEmpty, releases.isEmpty else { clearIntent(); return }
        guard waiting == nil else { return }
        let list = initial.kind == .album ? rows ?? [] : album
        let selected = initial.kind == .album ? list.first?.hit : initial
        let index = initial.kind == .album ? 0 : pick?.index
        guard let selected, let plan = CatalogueListening(selected, via: model.source, album: list, at: index),
              let client = accounts.client(for: model.source.id) else { clearIntent(); return }
        let stream: ListeningStream
        do {
            stream = try await accounts.stream(plan.tracks[plan.index], using: client)
        } catch {
            guard valid() else { return }
            clearIntent()
            // A missing recording or an unusable stream response does not
            // necessarily mean the listener should change the server login.
            if let error = error as? MusicLibraryError {
                switch error {
                case .missing, .invalidResponse, .invalidRequest: streamError = nil
                default: streamError = error
                }
            }
            noStream = true
            if initial.place == .unknown { cycle = UUID() }
            return
        }
        guard valid() else { return }
        clearIntent()
        finishRow()
        streamed = true
        noStream = false
        music.start(plan.tracks, at: plan.index, collection: nil, prepared: stream)
        music.useCatalogueArtwork(selected, via: model)
        if list.isEmpty { music.loadAlbumContext(for: plan.tracks[plan.index], hit: hit, via: model) }
        if initial.place == .unknown { cycle = UUID() }
    }

    @ViewBuilder private var requestActions: some View {
        if let activity {
            RequestProgress(status: activity.status).font(.headline)
            if activity.status == .uncertain {
                Text("The server may have received this request. Check the status before trying again.")
            } else if [.imported, .checking, .indexed].contains(activity.status) {
                Text("This version isn’t available in your library yet.")
            }
        } else if hit.inLibrary || hit.place == .yours {
            Text("This version isn’t available in your library yet.")
        } else if hit.place == .onServer {
            Text("On the server, outside this library.")
        } else if hit.place == .waiting {
            Text("Pending approval")
        } else if hit.requested == true {
            Text("Requested")
        } else if unavailable {
            Text("Couldn’t check your library.")
        } else if preparing || (!model.refreshed && model.activityError == nil) {
            ProgressView("Checking requests…")
        } else if hit.candidate != nil && model.refreshed {
            if streamed || (initial.kind == .album && rows?.first?.hit.identity != nil && !noStream) {
                requestButton.buttonStyle(.bordered)
            } else {
                requestButton.buttonStyle(.borderedProminent)
            }
        } else if model.activityError == nil {
            Text("This result doesn’t identify an exact recording or album.")
        }
        if problem || model.activityError != nil {
            Text("Couldn’t update your requests. Check again before sending another request.")
                .foregroundStyle(.secondary)
        }
    }

    private var requestButton: some View {
        Button {
            selectedRow = nil
            preparing = true
            problem = false
            Task {
                defer { preparing = false }
                let current = cycle
                await checkLibrary()
                guard isCurrent, current == cycle, model.ready, !checking, !unavailable,
                      matches.isEmpty, releases.isEmpty, activity == nil, !hit.inLibrary,
                      hit.place != .yours, hit.place != .waiting, hit.requested != true else { return }
                do {
                    let prepared = try await model.prepare(hit)
                    if isCurrent, current == cycle, model.ready { selection = prepared }
                }
                catch { if activity == nil { problem = true } }
            }
        } label: { Label("Request", systemImage: "plus.circle") }
            .disabled(model.sending != nil)
            .accessibilityIdentifier(pick == nil ? "catalogue.request" : "catalogue.rowRequest")
    }

    private func checkLibrary() async {
        checking = true
        var tracks: [MediaCore.MusicTrack] = []
        var albums: [MusicAlbum] = []
        var other: [MusicAlbum] = []
        let current = cycle
        let expected = readers
        var failed = !libraries.contains(model.source)
        if initial.place == .unknown, intent == nil, let identity = initial.identity, let client = model.client {
            resolved = nil
            let page = try? await client.search(initial.title)
            guard !Task.isCancelled, client === model.client, current == cycle, readers == expected else { return }
            if initial.kind == .album {
                resolved = page?.albums.first { $0.identity == identity }
            } else if let group = initial.remoteTrack?.releaseGroupMbid {
                // A song can have more than one release. Keep this release
                // group and the exact recording or leave it unavailable.
                resolved = page?.tracks.first { song in
                    song.identity == identity &&
                    song.remoteTrack?.releaseGroupMbid.caseInsensitiveCompare(group) == .orderedSame
                }
            }
        }
        let sources = libraries.filter { waiting == nil || $0 == model.source }
        let clients = sources.compactMap { accounts.client(for: $0.id) }
        let title = hit.title
        let reuse = intent != nil && waiting == nil && activity == nil && !noStream
        // Search independent readers concurrently. Present matches in the
        // user's source order, even when the second server finishes first.
        let results = await withTaskGroup(of: (UUID, MusicResults?).self) { group in
            for client in clients {
                group.addTask {
                    if reuse { return (client.readerID, try? await client.browseSearch(title, limit: 50)) }
                    return (client.readerID, try? await client.search(title, offset: 0, limit: 50))
                }
            }
            var pages = [UUID: MusicResults]()
            for await (id, result) in group { pages[id] = result }
            return pages
        }
        for library in sources {
            guard let client = accounts.client(for: library.id), client.scope == library.scope,
                  let result = results[client.readerID] else { failed = true; continue }
            if hit.kind == .track {
                tracks += CatalogueListening.recording(hit, in: result.tracks, scope: library.scope)
            } else if hit.kind == .album {
                for album in result.albums where album.id.scope == library.scope {
                    if CatalogueListening.matches(album, group: hit, songs: rows ?? []) {
                        albums.append(album)
                    } else if album.name.localizedCaseInsensitiveCompare(hit.title) == .orderedSame,
                              let artist = hit.artist, album.artist?.localizedCaseInsensitiveCompare(artist) == .orderedSame {
                        other.append(album)
                    }
                }
            }
        }
        guard !Task.isCancelled, model.ready, current == cycle, readers == expected else { return }
        unavailable = failed
        matches = tracks
        releases = albums
        alternatives = other
        checking = false
    }
}

private struct RequestConfirmation: View {
    let model: MusicDiscovery
    let item: DroppedNeedle.Confirmation
    let wait: (DroppedNeedle.Confirmation) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    #if os(tvOS)
                        Text("Confirm Request").font(.title.bold())
                    #endif
                    Text(verbatim: item.hit.title).font(.title2.bold())
                    Text(verbatim: item.hit.caption).font(.headline)
                    Text(verbatim: [model.source.name, model.source.username, URL(string: model.source.address)?.host()]
                        .compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                    if item.hit.kind == .track {
                        Text("One recording. If it’s already on the server, its album may join your library.")
                    } else {
                        Text("One album. The exact edition may vary.")
                    }
                    Text("The server may start immediately. Only request music you’re authorised to receive.")
                        .foregroundStyle(.secondary)
                    Button("Send Request") {
                        model.send(item)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("catalogue.send")
                    Text("Request & Play waits here for up to 2 minutes. Leaving stops playback from starting.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Request & Play") {
                        model.send(item)
                        if model.sending == item.activity.id { wait(item) }
                        dismiss()
                    }.accessibilityIdentifier("catalogue.requestPlay")
                    Button("Cancel", role: .cancel) {
                        Task { await model.client?.abandon(item) }
                        dismiss()
                    }.accessibilityIdentifier("catalogue.cancel")
                }
                #if os(tvOS)
                    .frame(maxWidth: 1040, alignment: .leading).padding(.vertical, 64)
                #else
                    .frame(maxWidth: 600, alignment: .leading).padding(24)
                #endif
            }
            #if !os(tvOS)
                .navigationTitle("Confirm Request")
            #endif
        }
        #if os(tvOS)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        #endif
    }
}
#endif
