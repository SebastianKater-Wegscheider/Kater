// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import MediaCore
import SwiftUI

/// A fictional catalogue for local review. There is deliberately no transport,
/// real server address, access to the playback queue or provider credential.
struct PreviewTitle: Identifiable, Hashable {
    let title: String
    let subtitle: String
    let subject: MediaRequest.Subject
    let symbol: String
    let color: Color
    var id: MediaRequest.Subject { subject }
    var provider: String {
        switch subject.provider {
        case .droppedNeedle: "DroppedNeedle"
        case .seerr: "Seerr"
        case .readMeABook: "ReadMeABook"
        }
    }

    static let payload = """
    {"artists":[{"kind":"artist","title":"Mara Vale","place":"not_held","in_library":false}],
    "albums":[
    {"kind":"album","title":"Harbour Lights","artist":"Mara Vale","year":2026,"place":"not_held","in_library":false,
    "musicbrainz_id":"03562890-66e4-4361-b530-ef7e0b8834ec"},
    {"kind":"album","title":"Night Windows","artist":"Vera Finn","year":2025,"place":"not_held","in_library":false,
    "musicbrainz_id":"ada233b9-dc18-4a56-847a-d4732bdf32ea"},
    {"kind":"album","title":"Live in Oslo","artist":"Mara Vale","year":2024,"place":"not_held","in_library":false,
    "musicbrainz_id":"15891093-f8b2-497e-a421-378db33dfcee"}],
    "tracks":[
    {"kind":"track","title":"Red Ferry","artist":"Mara Vale","disambiguation":"Studio","place":"not_held","in_library":false,
    "musicbrainz_id":"08954e60-3ede-498a-bc13-34f0af56cb89"},
    {"kind":"track","title":"Red Ferry","artist":"Mara Vale","disambiguation":"Live","place":"not_held","in_library":false,
    "musicbrainz_id":"36c3ee22-2f79-459d-b305-e38d6d1bc61b"}],
    "track_status":"ok","artist_status":"ok","album_status":"ok"}
    """

    static func music(_ hit: MusicCatalogue.Hit) -> Self? {
        guard let subject = hit.candidate, let artist = hit.artist else { return nil }
        let info = [artist, hit.disambiguation, hit.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
        return Self(title: hit.title, subtitle: info, subject: subject,
                    symbol: hit.kind == .track ? "waveform" : "opticaldisc",
                    color: hit.year == 2025 ? .indigo : hit.year == 2024 || hit.disambiguation == "Live" ? .teal : .pink)
    }
}

@MainActor @Observable
final class RequestPreview {
    enum Stage: String, Codable {
        case pending, checking, ready, denied, limited, uncertain
        var label: LocalizedStringKey {
            switch self {
            case .pending: "Pending approval"
            case .checking: "Waiting for library scan"
            case .ready: "Available in simulation"
            case .denied: "Request declined"
            case .limited: "Limit reached"
            case .uncertain: "Status unknown"
            }
        }
    }
    let scope: LibraryScope
    private let ephemeral: Bool
    private var context: CatalogueAccess.Context {
        .init(library: scope, account: scope.id, server: URL(string: "https://studio.example")!)
    }
    private(set) var access = CatalogueAccess()
    private var attempt: UUID?
    private(set) var states: [MediaRequest.Subject: Stage] = [:]
    private var key: String { "preview.requests." + scope.id.uuidString }
    var collection = PreviewCollection() {
        didSet {
            guard !ephemeral else { return }
            if let data = try? JSONEncoder().encode(collection) { UserDefaults.standard.set(data, forKey: key + ".collection") }
        }
    }
    var query = ""
    var saved = Set<MediaRequest.Subject>() {
        didSet {
            guard !ephemeral else { return }
            if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: key + ".saved") }
        }
    }

    init(scope: LibraryScope, ephemeral: Bool) {
        self.scope = scope
        self.ephemeral = ephemeral
        guard !ephemeral else { return }
        if let data = UserDefaults.standard.data(forKey: key + ".collection"),
           var snapshot = try? JSONDecoder().decode(PreviewCollection.self, from: data) {
            snapshot.offline = snapshot.offline.mapValues { $0 == .saving ? .interrupted : $0 }
            collection = snapshot
        }
        if let data = UserDefaults.standard.data(forKey: key + ".saved"),
           let ids = try? JSONDecoder().decode(Set<MediaRequest.Subject>.self, from: data) {
            saved = ids
        }
        if let data = UserDefaults.standard.data(forKey: key),
           let entries = try? JSONDecoder().decode([MediaRequest.Subject: Stage].self, from: data) {
            states = entries
        }
    }

    func begin() { attempt = access.begin(context, expires: Date().addingTimeInterval(300)) }
    func approve(_ allow: Bool, expired: Bool = false) {
        guard let attempt else { return }
        let now = Date()
        access.decide(attempt, context: context, now: expired ? now.addingTimeInterval(301) : now,
                      approvedUntil: allow ? now.addingTimeInterval(3600) : nil)
        refresh()
    }
    func refresh() {
        guard let id = access.beginSearch(context, now: Date()),
              let reply = try? MusicCatalogue(data: Data(PreviewTitle.payload.utf8)) else { return }
        access.receive(reply, id: id, context: context, now: Date())
    }
    func disconnect() {
        access.disconnect()
        attempt = nil
        query = ""
    }
    func confirm(_ item: PreviewTitle, outcome: Stage) {
        guard states[item.id] == nil else { return }
        if item.subject.provider == .droppedNeedle {
            refresh()
            guard access.results != nil else { return }
        }
        let pairing = MediaRequest.Pairing(library: scope, provider: item.subject.provider, account: scope.id)
        guard var request = MediaRequest(pairing: pairing, subject: item.subject) else { return }
        request.resolve(.missing, for: item.subject, in: scope)
        request.reconcile(.none, reference: nil, revision: 1, for: item.subject, from: pairing)
        guard let id = request.confirm(item.subject, eligible: true) else { return }
        if outcome == .uncertain { request.uncertain(id) }
        states[item.id] = outcome
        persist()
    }
    func check(_ item: PreviewTitle) {
        switch states[item.id] {
        case .uncertain: states[item.id] = .pending
        case .pending: states[item.id] = .checking
        case .checking: states[item.id] = .ready
        default: return
        }
        persist()
    }
    func reset() {
        states = [:]
        saved = []
        collection = PreviewCollection()
        if !ephemeral { Self.clear(id: scope.id) }
    }

    static func clear(id: UUID) {
        for suffix in ["", ".saved", ".collection"] {
            UserDefaults.standard.removeObject(forKey: "preview.requests." + id.uuidString + suffix)
        }
    }
    private func persist() {
        guard !ephemeral else { return }
        if let data = try? JSONEncoder().encode(states) { UserDefaults.standard.set(data, forKey: key) }
    }
}

struct CataloguePreview: View {
    @State private var model: RequestPreview
    @Environment(\.locale) private var locale
    @State private var resetting = false
    #if os(tvOS)
        @FocusState private var album: MediaRequest.Subject?
    #endif
    init(scope: LibraryScope, ephemeral: Bool = false) {
        _model = State(initialValue: RequestPreview(scope: scope, ephemeral: ephemeral))
    }

    private var films: [PreviewTitle] {
        [("North Shore", "1998"), ("North Shore", "2026")].map { name, year in
            .init(title: name, subtitle: year, subject: .film(id: "shore-" + year), symbol: "film", color: .indigo)
        }
    }
    private var seasons: [PreviewTitle] {
        [2, 3, 0].map { number in
            let detail = number == 0 ? locale.label("Specials") : String(format: locale.label("Season %lld"), Int64(number))
            return .init(title: "Blue Line", subtitle: detail, subject: .seasons(series: "blue", numbers: [number]),
                         symbol: "tv", color: .blue)
        }
    }
    private var books: [PreviewTitle] {
        [("Mira Dale", "English"), ("Elin West", "Deutsch")].map { name, language in
            .init(title: "The Glass Ferry", subtitle: name + " · " + language,
                  subject: .audiobook(edition: "ferry-" + language, narrator: name, language: language),
                  symbol: "books.vertical", color: .orange)
        }
    }
    private var music: [PreviewTitle] {
        guard let results = model.access.results else { return [] }
        return (results.tracks + results.albums).compactMap(PreviewTitle.music)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: sectionGap) {
            Label("Simulation only. Nothing is sent.", systemImage: "testtube.2")
                .foregroundStyle(.secondary).font(.callout)
            if model.access.phase == .approved {
                catalogue
            } else {
                consent
            }
            Divider()
            NavigationLink {
                List {
                    Section("Seerr · Jellyfin") {
                        Text("Blue Line · Season 1 available").foregroundStyle(.secondary)
                        ForEach(seasons.prefix(2)) { row($0) }
                    }
                    Section("Specials") {
                        row(seasons[2])
                    }
                    Section("Movies") { ForEach(films) { row($0) } }
                }.navigationTitle("Seerr").musicInset()
            } label: { Label("Seerr", systemImage: "tv") }
            NavigationLink {
                List(books) { row($0) }.navigationTitle("ReadMeABook").musicInset()
            } label: { Label("ReadMeABook", systemImage: "books.vertical") }
            if !model.states.isEmpty || !model.saved.isEmpty {
                NavigationLink {
                    List {
                        let entries = music + films + seasons + books
                        Section("My Requests") {
                            ForEach(entries.filter { model.states[$0.id] != nil }) { row($0) }
                            if model.access.phase != .approved { Text("Connect the preview to see music requests.") }
                        }
                        Section("Saved for Later") {
                            ForEach(entries.filter { model.saved.contains($0.id) }) { row($0) }
                        }
                        Button("Reset Simulation", role: .destructive) { resetting = true }
                            .confirmationDialog("Reset Simulation?", isPresented: $resetting, titleVisibility: .visible) {
                                Button("Reset Simulation", role: .destructive) { model.reset() }
                                Button("Cancel", role: .cancel) {}
                            }
                    }.navigationTitle("My Requests").musicInset()
                } label: { Label("My Requests", systemImage: "clock") }
            }
        }
    }

    @ViewBuilder private var consent: some View {
        Text("DroppedNeedle").font(.title2.bold()).accessibilityAddTraits(.isHeader)
        switch model.access.phase {
        case .library:
            Text("Explore a fictional catalogue. A real session would use your account permissions and could share searches with music services.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Explore Catalogue") { model.begin() }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("preview.explore")
        case .pending:
            Text(verbatim: "KTR 123").font(.title.monospaced().bold())
            Button("Simulate Approval") { model.approve(true) }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("preview.approve")
            Button("Cancel") { model.disconnect() }
            Button("Access Denied") { model.approve(false) }
            Button("Code Expired") { model.approve(false, expired: true) }
        case .denied, .expired:
            Text(model.access.phase == .expired ? LocalizedStringKey("Code Expired") : "Access Denied")
            Button("Retry") { model.begin() }
            Button("Cancel") { model.disconnect() }
        case .approved: EmptyView()
        }
    }

    @ViewBuilder private var catalogue: some View {
        @Bindable var model = model
        let query = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = music.filter { query.isEmpty || ($0.title + " " + $0.subtitle).localizedCaseInsensitiveContains(query) }
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search the catalogue", text: $model.query)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("preview.search")
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        if matches.isEmpty {
            ContentUnavailableView("No results", systemImage: "magnifyingglass")
        } else {
            let albums = matches.filter { if case .album = $0.subject { true } else { false } }
            if !albums.isEmpty {
                Text("Popular Albums").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: sectionGap) {
                        ForEach(albums) { item in
                            NavigationLink {
                                PreviewDetail(model: model, item: item)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    PreviewCover(item: item)
                                    Text(verbatim: item.title).font(.headline)
                                    Text(verbatim: item.subtitle).font(.callout).foregroundStyle(.secondary)
                                }.frame(width: coverWidth).fixedSize(horizontal: false, vertical: true)
                            }
                            #if os(tvOS)
                                .buttonStyle(.card)
                                .focused($album, equals: item.id)
                                .onAppear { if item.id == albums.first?.id { album = item.id } }
                            #else
                                .buttonStyle(.plain)
                            #endif
                        }
                    }
                }.scrollIndicators(.hidden)
                #if os(tvOS)
                    .scrollClipDisabled()
                #endif
            }
            let songs = matches.filter { if case .recording = $0.subject { true } else { false } }
            if !songs.isEmpty {
                Text("Songs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(songs) { row($0) }
            }
            if query.isEmpty {
                Text("Artists").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(["Mara Vale", "Vera Finn"], id: \.self) { artist in
                    Button { model.query = artist } label: {
                        HStack(spacing: 16) {
                            Image(systemName: "person.fill")
                                .font(.title2).foregroundStyle(.white)
                                .frame(width: coverWidth * 0.39, height: coverWidth * 0.39)
                                .background(artist == "Mara Vale" ? Color.teal.gradient : Color.indigo.gradient, in: Circle())
                                .accessibilityHidden(true)
                            Text(verbatim: artist).font(.headline)
                            Spacer()
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                        }.contentShape(Rectangle())
                    }
                    #if !os(tvOS)
                        .buttonStyle(.plain)
                    #endif
                }
            }
        }
        Button("Disconnect") { model.disconnect() }
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    model.refresh()
                }
            }
    }

    private var sectionGap: CGFloat {
        #if os(tvOS)
            52
        #else
            26
        #endif
    }

    private var coverWidth: CGFloat {
        #if os(tvOS)
            286
        #else
            154
        #endif
    }

    private func row(_ item: PreviewTitle) -> some View {
        NavigationLink {
            PreviewDetail(model: model, item: item)
        } label: {
            HStack(spacing: 16) {
                PreviewCover(item: item).frame(width: coverWidth * 0.39, height: coverWidth * 0.39)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: item.title).font(.headline)
                    Text(verbatim: item.subtitle).foregroundStyle(.secondary)
                    if let state = model.states[item.id] { Text(state.label).font(.callout) }
                }
                Spacer()
                if case .recording = item.subject {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }.contentShape(Rectangle())
        }
        #if !os(tvOS)
            .buttonStyle(.plain)
        #endif
    }
}

private struct PreviewCover: View {
    let item: PreviewTitle
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if item.subject.provider == .droppedNeedle {
                    Canvas { context, size in
                        context.scaleBy(x: size.width, y: size.height)
                        let night = item.title == "Night Windows"
                        let live = item.subtitle.hasSuffix("Live") || item.title == "Live in Oslo"
                        let sky: [Color] = night ? [.indigo, .black, .orange] :
                            live ? [.indigo, .cyan, .blue] : [.purple, .pink, .orange]
                        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
                        context.fill(Path(bounds), with: .linearGradient(Gradient(colors: sky), startPoint: .zero,
                                                                       endPoint: CGPoint(x: 0, y: 0.8)))
                        if night {
                            for (i, top) in [0.34, 0.14, 0.48, 0.27, 0.41].enumerated() {
                                let x = 0.04 + CGFloat(i) * 0.19
                                context.fill(Path(CGRect(x: x, y: top, width: 0.17, height: 0.94 - top)), with: .color(.black))
                                for j in 1...3 {
                                    context.fill(Path(CGRect(x: x + 0.04, y: top + Double(j) * 0.09, width: 0.09, height: 0.018)),
                                                 with: .color((i + j).isMultiple(of: 3) ? .gray : .yellow))
                                }
                            }
                        } else {
                            context.fill(Path(ellipseIn: CGRect(x: 0.36, y: 0.23, width: 0.36, height: 0.36)),
                                         with: .color(live ? .white : Color(red: 1, green: 0.84, blue: 0.51)))
                            for i in 0...1 {
                                var ridge = Path()
                                ridge.move(to: CGPoint(x: 0, y: 0.38 + 0.11 * Double(i)))
                                ridge.addLine(to: CGPoint(x: 0.51, y: 0.68))
                                ridge.addLine(to: CGPoint(x: 1, y: 0.46 + 0.10 * Double(i)))
                                ridge.addLine(to: CGPoint(x: 1, y: 0.72))
                                ridge.addLine(to: CGPoint(x: 0, y: 0.72))
                                ridge.closeSubpath()
                                context.fill(ridge, with: .color(.black.opacity(0.39)))
                            }
                            context.fill(Path(CGRect(x: 0, y: 0.72, width: 1, height: 0.28)),
                                         with: .linearGradient(Gradient(colors: [.white.opacity(0.18), .indigo]),
                                                               startPoint: CGPoint(x: 0, y: 0.72), endPoint: CGPoint(x: 0, y: 1)))
                            for i in 0...4 {
                                let w = 0.22 - 0.04 * Double(i)
                                context.fill(Path(CGRect(x: 0.54 - w / 2, y: 0.74 + Double(i) * 0.04, width: w, height: 0.01)),
                                             with: .color(.white.opacity(0.75)))
                            }
                        }
                    }
                } else {
                    LinearGradient(colors: [item.color, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { Image(systemName: item.symbol).resizable().scaledToFit().scaleEffect(0.52).foregroundStyle(.white) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

private struct PreviewDetail: View {
    let model: RequestPreview
    let item: PreviewTitle
    @State private var confirming = false
    #if os(tvOS)
        @FocusState private var primary: Bool
    #endif
    @State private var outcome = RequestPreview.Stage.pending

    var body: some View {
        ScrollView {
            #if os(tvOS)
                HStack(alignment: .center, spacing: 100) {
                    PreviewCover(item: item).frame(width: 520, height: 520)
                    details
                }.padding(.top, 65)
            #else
                VStack(spacing: 24) {
                    PreviewCover(item: item).frame(maxWidth: 230)
                    details
                }.padding(24).frame(maxWidth: .infinity)
            #endif
        }.musicInset()
    }

    private var details: some View {
        VStack(spacing: 24) {
            Text(verbatim: item.title).font(.title.bold())
            Text(verbatim: item.subtitle).font(.title3)
            Text(verbatim: item.provider).foregroundStyle(.secondary)
            Text("Simulation only. Nothing is sent.").font(.callout)
            if let state = model.states[item.id] {
                Text(state.label).font(.headline).accessibilityIdentifier("preview.status")
                if state == .ready, case .recording = item.subject {
                    NavigationLink("Collection Preview") { PreviewCollectionView(model: model, item: item) }
                }
                if [.pending, .checking, .uncertain].contains(state) {
                    Button("Refresh Status") { model.check(item) }.buttonStyle(.borderedProminent)
                }
            } else {
                Button("Request") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("preview.request")
                    #if os(tvOS)
                        .focused($primary)
                        .defaultFocus($primary, true)
                        .onAppear { primary = true }
                    #endif
                    .alert("Confirm Request", isPresented: $confirming) {
                        Button("Simulate Request") { model.confirm(item, outcome: outcome) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(verbatim: [item.title, item.subtitle, item.provider].joined(separator: " · "))
                    }
                Picker("Simulated response", selection: $outcome) {
                    ForEach([RequestPreview.Stage.pending, .checking, .uncertain, .limited, .denied], id: \.self) { state in
                        Text(state.label).tag(state)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("preview.outcome")
            }
            if model.saved.contains(item.id) {
                Button("Remove from Saved") { model.saved.remove(item.id) }
            } else {
                Button("Save for Later") { model.saved.insert(item.id) }
            }
        }
    }
}
#endif
