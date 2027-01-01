// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import MediaCore
import SwiftUI

struct MusicCataloguePanel: View {
    @Bindable var model: MusicDiscovery
    var systemSearch = false
    let close: () -> Void
    @State private var disconnecting = false
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(alignment: .leading, spacing: MusicLayout.gap) {
            switch model.phase {
            case .idle, .connecting:
                ProgressView("Connecting…")
                Button("Cancel") { model.cancelApproval() }
            case .consent:
                consent
            case .waiting(let approval):
                approvalView(approval)
            case .failed(let reason):
                VStack(alignment: .leading, spacing: 18) {
                    Label("Catalogue unavailable", systemImage: "exclamationmark.triangle")
                        .font(.title2.bold())
                    message(reason)
                    Text("Your music library stays connected.").foregroundStyle(.secondary)
                    if reason == .offline || reason == .limited {
                        Button("Try Again") { model.connect(approved: false) }
                    } else {
                        Button("Connect Catalogue") { model.cancelApproval() }
                    }
                    Button("Library", action: close)
                }
            case .ready:
                if !systemSearch { search }
                if model.searched.isEmpty { charts }
                else if model.searching { ProgressView("Searching…") }
                else if let reason = model.searchError {
                    message(reason)
                    Button("Try Again") { model.search() }
                } else if let page = model.results {
                    CatalogueResults(model: model, page: page).id(model.searched)
                }
                NavigationLink {
                    PersonalMusicActivity(model: model)
                } label: { Label("My Requests", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("catalogue.activity")
                Button("Disconnect Catalogue") { disconnecting = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { model.open() }
        .onChange(of: scene) {
            if scene == .active, model.ready { Task { await model.refresh() } }
        }
        .confirmationDialog("Disconnect Catalogue?", isPresented: $disconnecting, titleVisibility: .visible) {
            Button("Disconnect Catalogue", role: .destructive) {
                Task {
                    await model.disconnect()
                    if case .consent = model.phase { close() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove catalogue access on this device. Your music and requests stay on the server. Revoke the session there to end access remotely.")
        }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(verbatim: model.source.name).font(.title2.bold())
            if let host = URL(string: model.source.address)?.host() {
                Text(verbatim: [model.source.username, host].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
            Text("Sign in to DroppedNeedle with the same account. This session has all its permissions, including any administrator rights.")
            Text("The server may send your searches to other music services.")
                .foregroundStyle(.secondary)
            Button("Connect Catalogue") { model.connect(approved: true) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("catalogue.connect")
            Button("Cancel", action: close)
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    private func approvalView(_ approval: DroppedNeedle.Approval) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Approve Access").font(.title2.bold())
            #if os(tvOS)
                Text("Open this address on your phone. Check the account and approve this code.")
            #else
                Text("Check the account and code in your browser, then return to Kater.")
            #endif
            Text(verbatim: approval.code).font(.largeTitle.bold().monospaced())
                .accessibilityIdentifier("catalogue.code")
            Text(verbatim: approval.address.absoluteString)
                .font(.callout).foregroundStyle(.secondary)
            #if !os(tvOS)
                Link("Open in Browser", destination: approval.link)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("catalogue.browser")
            #endif
            ProgressView("Waiting for approval…")
            Button("Cancel") { model.cancelApproval() }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    @ViewBuilder private func message(_ reason: DroppedNeedle.Failure) -> some View {
        switch reason {
        case .address: Text("Check the server’s public HTTPS address and the library address.")
        case .registration: Text("Ask the server administrator to enable code sign-in for Kater Test.")
        case .denied: Text("Access denied")
        case .expired: Text("Code expired")
        case .wrongAccount: Text("Sign in with the account used for this music library.")
        case .reconnect: Text("Your catalogue session ended. Connect again to continue.")
        case .limited: Text("Too many requests. Try again later.")
        case .unavailable, .invalid: Text("This server could not provide the catalogue.")
        case .offline: Text("Check your connection and try again.")
        }
    }

    private func submit() {
        #if !os(tvOS)
            typing = false
        #endif
        model.search()
    }

    private var search: some View {
        HStack {
            #if !os(tvOS)
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            #endif
            TextField("Search the catalogue", text: $model.query)
                .accessibilityIdentifier("catalogue.query")
                .focused($typing)
                .submitLabel(.search)
                .onSubmit { submit() }
            if !model.query.isEmpty || !model.searched.isEmpty {
                Button {
                    model.query = ""
                    model.search()
                } label: {
                    Label("Clear Search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
            }
            Button("Search") { submit() }
                .disabled(model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("catalogue.search")
        }
        #if !os(tvOS)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 13))
        #endif
    }

    @ViewBuilder private var charts: some View {
        if !model.albums.isEmpty {
            CatalogueShelf(model: model, title: "Popular Albums", items: model.albums)
        }
        if !model.artists.isEmpty {
            CatalogueShelf(model: model, title: "Trending Artists", items: model.artists)
        }
        if model.loading {
            ProgressView("Loading music…")
        } else if model.chartFailure || (model.albums.isEmpty && model.artists.isEmpty) {
            Text("No charts available. You can still search the catalogue.").foregroundStyle(.secondary)
            Button("Refresh") { Task { await model.charts() } }
        }
    }
}

struct CatalogueArtwork: View {
    let model: MusicDiscovery
    let hit: MusicCatalogue.Hit
    var onlyWhenVisible = false
    @State private var bitmap: BookImage?
    @State private var visible = false

    var body: some View {
        Color.secondary.opacity(0.13)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let bitmap {
                    #if os(macOS)
                        Image(nsImage: bitmap).resizable().scaledToFill()
                    #else
                        Image(uiImage: bitmap).resizable().scaledToFill()
                    #endif
                } else {
                    Image(systemName: hit.kind == .artist ? "person.fill" : "music.note")
                        .resizable().scaledToFit().foregroundStyle(.secondary).scaleEffect(0.45)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: hit.kind == .artist ? 1000 : 9))
            .accessibilityHidden(true)
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
            .task(id: !onlyWhenVisible || visible ? hit : nil) {
                bitmap = nil
                guard !onlyWhenVisible || visible else { return }
                guard let client = model.client, let data = try? await client.artwork(for: hit),
                      !Task.isCancelled, model.client === client else { return }
                bitmap = BookImage(data: data)
            }
    }
}

struct CatalogueShelf: View {
    let model: MusicDiscovery
    let title: LocalizedStringKey
    let items: [MusicCatalogue.Hit]

    @Environment(\.dynamicTypeSize) private var type
    private var lineCount: Int { type.isAccessibilitySize ? 4 : 2 }
    private var tiles: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, hit in
            NavigationLink {
                CatalogueDestination(model: model, hit: hit)
            } label: {
                VStack(alignment: .leading, spacing: 9) {
                    CatalogueArtwork(model: model, hit: hit, onlyWhenVisible: true)
                        .frame(width: MusicLayout.tile, height: MusicLayout.tile)
                    Text(verbatim: hit.title).font(.body.weight(.medium)).lineLimit(lineCount, reservesSpace: items.count > 24)
                        .fixedSize(horizontal: false, vertical: true)
                    if let row = model.status(hit) {
                        RequestProgress(status: row.status).font(.callout)
                    } else if !hit.caption.isEmpty {
                        Text(verbatim: hit.caption).font(.callout).foregroundStyle(.secondary)
                            .lineLimit(lineCount, reservesSpace: items.count > 24).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(width: MusicLayout.tile, alignment: .leading)
            }
            #if !os(tvOS)
            .buttonStyle(.plain)
            #endif
            .accessibilityIdentifier(hit.kind == .artist ? "catalogue.artist" : "catalogue.tile")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                if items.count > 24 {
                    LazyHStack(alignment: .top, spacing: MusicLayout.gap / 2) { tiles }.scrollTargetLayout()
                } else {
                    HStack(alignment: .top, spacing: MusicLayout.gap / 2) { tiles }.scrollTargetLayout()
                }
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
        #if os(tvOS)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        #endif
    }
}

/// Short-lived, read-only lookups of the most likely selections. Fetch no
/// external streams and never infer availability from a cached negative
/// when reviewing a request.
struct PrepareRecordings: ViewModifier {
    let model: MusicDiscovery
    let songs: [MusicCatalogue.Hit]
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scene

    func body(content: Content) -> some View {
        let accounts = library.music.accounts
        let reader = accounts.client(for: model.preferred.id)
        let candidates = scene == .active ? Array(songs.prefix(2)) : []
        content.task(id: candidates) {
            guard !candidates.isEmpty, let reader, reader.scope == model.preferred.scope else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            for song in candidates where song.identity != nil && song.kind == .track {
                guard !Task.isCancelled, model.ready, !library.selectingProfile,
                      library.profile.scopeID == reader.scope.profileID,
                      accounts.client(for: model.preferred.id)?.readerID == reader.readerID else { return }
                _ = try? await reader.browseSearch(song.title, limit: 50)
            }
        }
    }
}

struct CatalogueResults: View {
    let model: MusicDiscovery
    let page: MusicCatalogue
    @State private var expanded = false

    var body: some View {
        if page.incomplete {
            Text("Some results are still missing.").foregroundStyle(.secondary)
            Button("Try Again") { model.search() }
        }
        if page.artistsFirst { artists }
        if page.albumsFirst { albums }
        if !page.tracks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Songs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                let preview = expanded ? page.tracks.count : 4
                ForEach(Array(page.tracks.prefix(preview).enumerated()), id: \.offset) { _, hit in
                    CatalogueRow(model: model, hit: hit)
                }
                if page.tracks.count > preview {
                    Button("Show More") { expanded = true }
                        .accessibilityIdentifier("catalogue.moreSongs")
                }
            }
            .modifier(PrepareRecordings(model: model, songs: page.tracks))
        }
        if !page.albumsFirst { albums }
        if !page.artistsFirst { artists }
        if page.albums.isEmpty && page.artists.isEmpty && page.tracks.isEmpty && !page.incomplete {
            ContentUnavailableView("No results", systemImage: "magnifyingglass")
        }
    }

    @ViewBuilder private var artists: some View {
        if !page.artists.isEmpty { CatalogueShelf(model: model, title: "Artists", items: page.artists) }
    }

    @ViewBuilder private var albums: some View {
        if !page.albums.isEmpty { CatalogueShelf(model: model, title: "Albums", items: page.albums) }
    }
}

struct CatalogueRow: View {
    let model: MusicDiscovery
    let hit: MusicCatalogue.Hit

    var playOnOpen = true

    var body: some View {
        NavigationLink {
            CatalogueDestination(model: model, hit: hit, playOnOpen: playOnOpen)
        } label: {
            HStack(spacing: 14) {
                CatalogueArtwork(model: model, hit: hit, onlyWhenVisible: true).frame(width: MusicLayout.tile * 0.38, height: MusicLayout.tile * 0.38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: hit.title).font(.body.weight(.medium))
                    Text(verbatim: hit.caption).font(.callout).foregroundStyle(.secondary)
                    if let row = model.status(hit) { RequestProgress(status: row.status).font(.callout) }
                    else if hit.inLibrary || hit.place == .yours { Text("In Library").font(.caption) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }
        #if !os(tvOS)
        .buttonStyle(.plain)
        #endif
        .accessibilityIdentifier("catalogue.result")
    }
}

extension MusicCatalogue.Hit {
    var caption: String {
        [artist, disambiguation, remoteTrack?.albumTitle, typeInfo, year.map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
#endif
