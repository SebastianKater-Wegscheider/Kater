// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import MediaCore
import SwiftUI

extension PersonalRequest.State {
    var label: LocalizedStringKey {
        switch self {
        case .pending: "Pending approval"
        case .approved: "Approved"
        case .upcoming: "Upcoming release"
        case .processing: "In progress"
        case .complete: "Request fulfilled"
        case .denied: "Declined"
        case .failed: "Request failed"
        case .cancelled: "Cancelled"
        case .uncertain: "Check request status"
        case .unknown: "Status unavailable"
        }
    }
}

@Observable @MainActor
final class RequestBrowser {
    let pair: RequestPair
    let target: RequestTarget
    let revealVideo: (() -> Void)?
    private(set) var client: PersonalCatalogue?
    private(set) var activity = [PersonalRequest]()
    private var revision = UUID()
    private(set) var problem: RequestFailure?
    private(set) var ready = false

    init(pair: RequestPair, target: RequestTarget, revealVideo: (() -> Void)?) {
        self.revealVideo = revealVideo
        self.pair = pair
        self.target = target
    }

    func valid(_ library: Library) -> Bool {
        target.id == pair.library && target.profile == pair.profile &&
        library.requestTargets.contains(target) && library.requestPairs[target.id] == pair
    }

    func clear() {
        revision = UUID()
        let old = client
        Task { await old?.end() }
        client = nil
        activity = []
        ready = false
    }

    func load(_ library: Library) async {
        guard valid(library) else { clear(); return }
        let current = UUID()
        revision = current
        problem = nil
        do {
            if client == nil {
                let fresh = try await library.requestVault.requestCatalogue(pair, profile: library.profile.id)
                guard revision == current, valid(library), !Task.isCancelled else { await fresh.end(); return }
                client = fresh
            }
            guard let client else { return }
            let rows = try await client.history()
            guard revision == current, valid(library), !Task.isCancelled else { return }
            activity = rows
            ready = true
        } catch {
            guard revision == current, !Task.isCancelled else { return }
            ready = false
            problem = .problem(error)
            if problem == .expired || problem == .forbidden || problem == .changed { clear() }
        }
    }

    func record(_ request: PersonalRequest) {
        activity.removeAll { $0.id == request.id }
        activity.insert(request, at: 0)
    }
}

struct RequestSearchPage: View {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scene
    @State private var model: RequestBrowser
    @State private var text: String
    @State private var submitted = ""
    @State private var results = [RequestTitle]()
    @State private var task: Task<Void, Never>?
    @State private var searching = false
    @State private var problem: RequestFailure?
    @State private var initial = true
    private let seed: String

    init(target: RequestTarget, pair: RequestPair, seed: String, revealVideo: (() -> Void)?) {
        _model = State(initialValue: RequestBrowser(pair: pair, target: target, revealVideo: revealVideo))
        self.seed = seed
        _text = State(initialValue: seed)
    }

    var body: some View {
        List {
            if model.valid(library) {
                Section {
                    TextField("Search", text: $text)
                        .accessibilityIdentifier("request.query")
                        .onSubmit { search() }
                    if searching {
                        ProgressView("Searching…")
                        Button("Cancel", role: .cancel) { task?.cancel(); searching = false }
                    } else {
                        Button { search() } label: { Label("Search", systemImage: "magnifyingglass") }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.client == nil)
                            .accessibilityIdentifier("request.search")
                    }
                } footer: {
                    Text(verbatim: [model.pair.name, model.target.name].joined(separator: " · "))
                }
                if let issue = problem ?? model.problem {
                    Section {
                        Text(issue.message)
                        Button("Retry") {
                            task?.cancel()
                            task = Task { await model.load(library); if model.ready { search() } }
                        }
                    }
                }
                if !searching && !submitted.isEmpty && problem == nil {
                    if results.isEmpty { Text("No results for “\(submitted)”").foregroundStyle(.secondary) }
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, hit in
                        NavigationLink { RequestedTitleView(model: model, hit: hit) } label: {
                            RequestTitleLabel(item: hit, state: model.activity.first { $0.item.id == hit.id }?.state)
                        }
                        .accessibilityIdentifier("request.item." + String(index))
                    }
                }
                Section {
                    NavigationLink { RequestHistory(model: model) } label: {
                        Label("My Requests", systemImage: "clock")
                    }.accessibilityIdentifier("request.history")
                }
            } else {
                Text("This connection is no longer available.")
            }
        }
        .navigationTitle(Text(verbatim: model.pair.service.rawValue))
        .task(id: scene) {
            guard scene == .active else { return }
            await model.load(library)
            guard initial, !Task.isCancelled else { return }
            initial = false
            if !seed.isEmpty, text == seed, model.ready { search() }
        }
        .onChange(of: text) {
            task?.cancel()
            searching = false
            submitted = ""
            results = []
            problem = nil
        }
        .onChange(of: model.valid(library)) {
            if !model.valid(library) { task?.cancel(); results = []; model.clear() }
        }
        .onDisappear { task?.cancel(); searching = false }
    }

    private func search() {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, let client = model.client, model.valid(library) else { return }
        task?.cancel()
        searching = true
        problem = nil
        submitted = ""
        results = []
        task = Task {
            defer { if !Task.isCancelled { searching = false } }
            do {
                let found = try await client.search(term)
                guard !Task.isCancelled, model.valid(library),
                      text.trimmingCharacters(in: .whitespacesAndNewlines) == term else { return }
                submitted = term
                results = found
            } catch { if !Task.isCancelled { problem = .problem(error) } }
        }
    }
}

private struct RequestHistory: View {
    let model: RequestBrowser
    @Environment(Library.self) private var library
    @State private var revision = UUID()
    @State private var loading = true

    var body: some View {
        List {
            if model.valid(library) {
                if loading { ProgressView() }
                if let issue = model.problem { Text(issue.message) }
                if !loading && model.activity.isEmpty && model.problem == nil { Text("No requests yet") }
                ForEach(model.activity) { row in
                    RequestHistoryLink(model: model, record: row)
                }
                Button("Refresh") { revision = UUID() }.disabled(loading)
            }
        }.navigationTitle("My Requests")
        .task(id: revision) {
            loading = true
            await model.load(library)
            loading = false
        }
    }
}

private struct RequestHistoryLink: View {
    let model: RequestBrowser
    let record: PersonalRequest
    @State private var updated: PersonalRequest?

    var body: some View {
        let row = updated ?? record
        NavigationLink {
            RequestedTitleView(model: model, hit: row.item, original: row)
        } label: {
            RequestTitleLabel(item: row.item, state: row.state, seasons: row.seasons)
        }.task(id: record) { updated = try? await model.client?.refreshed(record) }
    }
}

struct RequestTitleLabel: View {
    let item: RequestTitle
    let state: PersonalRequest.State?
    var seasons: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: item.title).font(.headline)
            HStack {
                switch item.kind {
                case .movie: Text("Movie")
                case .tv: Text("TV Show")
                case .audiobook: Text("Audiobook")
                }
                if let year = item.year { Text(verbatim: year) }
            }.foregroundStyle(.secondary)
            if let author = item.author { Text(verbatim: author) }
            if let narrator = item.narrator { Text(verbatim: narrator).foregroundStyle(.secondary) }
            if !seasons.isEmpty {
                LabeledContent("Seasons", value: seasons.sorted().map(String.init).joined(separator: ", "))
            }
            if let state { Text(state.label).font(.callout) }
        }.accessibilityElement(children: .combine)
    }
}
#endif
