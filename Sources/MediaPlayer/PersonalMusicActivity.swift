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
                        CatalogueRow(model: model, hit: row.hit)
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

    var body: some View {
        if !model.ready {
            ContentUnavailableView("Return to Discover to reconnect the catalogue.", systemImage: "person.crop.circle.badge.exclamationmark")
        } else if hit.kind == .artist {
            CatalogueArtist(model: model, hit: hit)
        } else {
            CatalogueDetail(model: model, initial: hit)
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

private struct CatalogueTracklist: View {
    let model: MusicDiscovery
    let album: MusicCatalogue.Hit
    @State private var rows: [DroppedNeedle.AlbumSong]?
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
                        NavigationLink { CatalogueDestination(model: model, hit: song.hit) } label: { label(song) }
                            #if !os(tvOS)
                            .buttonStyle(.plain)
                            #endif
                            .accessibilityIdentifier("catalogue.albumSong")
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

    var body: some View {
        ScrollView {
            #if os(tvOS)
                HStack(alignment: .top, spacing: 90) {
                    cover.frame(width: 472)
                    actions.frame(maxWidth: 850, alignment: .leading)
                }.padding(.vertical, 64)
                songs.frame(maxWidth: 1300)
            #else
                VStack(spacing: 28) {
                    cover.frame(maxWidth: 235)
                    actions
                    songs
                }.frame(maxWidth: 560).padding(.horizontal, 22).padding(.vertical, 28)
            #endif
        }
        .musicInset()
        #if os(tvOS)
        .fullScreenCover(item: $selection) { item in
            RequestConfirmation(model: model, item: item)
        }
        #else
        .sheet(item: $selection) { item in
            RequestConfirmation(model: model, item: item)
        }
        #endif
        .task(id: scene) {
            guard scene == .active else { return }
            await model.refresh()
            await model.observeChanges()
        }
        .task(id: cycle) { await checkLibrary() }
        .onChange(of: readers) {
            matches = []
            releases = []
            alternatives = []
            selection = nil
            cycle = UUID()
        }
        .onChange(of: model.revision) {
            if matches.isEmpty && releases.isEmpty, let row = activity,
               [.imported, .checking, .indexed, .uncertain].contains(row.status) {
                cycle = UUID()
            }
        }
        .onChange(of: scene) { if scene == .active { cycle = UUID() } }
    }

    @ViewBuilder private var songs: some View {
        if initial.kind == .album, initial.identity != nil {
            CatalogueTracklist(model: model, album: initial)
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
            if sending { ProgressView("Sending request…") }
            else if checking { ProgressView("Checking library…") }
            else if !matches.isEmpty || !releases.isEmpty {
                playback
            } else {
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
            if !checking && !sending && matches.isEmpty && releases.isEmpty {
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
                    music.start([track], at: 0, collection: nil)
                } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("catalogue.play")
            }
        }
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
            Button {
                preparing = true
                problem = false
                Task {
                    defer { preparing = false }
                    let current = cycle
                    await checkLibrary()
                    guard current == cycle, model.ready, !checking, !unavailable,
                          matches.isEmpty, releases.isEmpty, activity == nil, !hit.inLibrary,
                          hit.place != .yours, hit.place != .waiting, hit.requested != true else { return }
                    do {
                        let prepared = try await model.prepare(hit)
                        if current == cycle, model.ready { selection = prepared }
                    }
                    catch { if activity == nil { problem = true } }
                }
            } label: { Label("Request", systemImage: "plus.circle") }
                .buttonStyle(.borderedProminent)
                .disabled(model.sending != nil)
                .accessibilityIdentifier("catalogue.request")
        } else if model.activityError == nil {
            Text("This result doesn’t identify an exact recording or album.")
        }
        if problem || model.activityError != nil {
            Text("Couldn’t update your requests. Check again before sending another request.")
                .foregroundStyle(.secondary)
        }
    }

    private func checkLibrary() async {
        checking = true
        var tracks: [MediaCore.MusicTrack] = []
        var albums: [MusicAlbum] = []
        var other: [MusicAlbum] = []
        let current = cycle
        let expected = readers
        var failed = !libraries.contains(model.source)
        if initial.place == .unknown, let identity = initial.identity, let client = model.client {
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
        for library in libraries {
            guard let client = accounts.client(for: library.id) else { failed = true; continue }
            do {
                let result = try await client.search(hit.title, offset: 0, limit: 50)
                guard !Task.isCancelled, model.ready, client.scope == library.scope,
                      current == cycle, readers == expected else { return }
                if hit.kind == .track, let id = hit.identity {
                    tracks += result.tracks.filter { $0.id.scope == library.scope && $0.musicBrainzID == id }
                } else if hit.kind == .album {
                    for album in result.albums where album.id.scope == library.scope {
                        if let id = hit.identity, album.releaseID == id {
                            albums.append(album)
                        } else if album.name.localizedCaseInsensitiveCompare(hit.title) == .orderedSame,
                                  let artist = hit.artist, album.artist?.localizedCaseInsensitiveCompare(artist) == .orderedSame {
                            other.append(album)
                        }
                    }
                }
            } catch {
                // A failed reader cannot prove this title is missing.
                failed = true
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
