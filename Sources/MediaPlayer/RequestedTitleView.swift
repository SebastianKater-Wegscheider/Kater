// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import MediaCore
import SwiftUI

struct RequestedTitleView: View {
    let model: RequestBrowser
    let hit: RequestTitle
    var original: PersonalRequest?
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scene
    @State private var resolved: RequestTitle?
    @State private var selected = Set<Int>()
    @State private var review: RequestReview?
    @State private var issue: RequestFailure?
    @State private var checking = true
    @State private var submitting = false
    @State private var checked = false
    @State private var cycle = UUID()
    @State private var choosing: Audiobook?
    @State private var activeSeason: Int?
    @State private var lastSubmission: PersonalRequest?
    @State private var preparing = false
    @State private var preparation: Task<Void, Never>?

    private var item: RequestTitle { resolved ?? hit }
    private var activity: [PersonalRequest] { model.activity.filter { $0.item.id == item.id } }
    private var status: PersonalRequest? {
        let selection = lastSubmission ?? original
        if let selection, let current = activity.first(where: { $0.id == selection.id }) { return current }
        return activity.first(where: { $0.state.active }) ?? activity.first ?? selection
    }
    private var audio: Listening { library.listening }
    private var films: [Film] {
        guard checked, item.service == .seerr, model.valid(library), library.failures[model.target.id] == nil,
              let metadata = library.libraries[model.target.id]?.metadata else { return [] }
        let visible = library.films.filter { library.account(for: $0)?.id == model.target.id }
        return RequestAvailability.video(item, visible: visible, metadata: metadata)
    }
    private var recordings: RequestAvailability.Editions {
        let allowed = checked && model.valid(library) && audio.connection?.connection == model.target.id &&
                      audio.enabled && audio.catalogueIssue == nil
        return RequestAvailability.recordings(item, delivered: status?.libraryAsin, books: allowed ? audio.books : [])
    }

    private func reserved(_ id: Int) -> Bool {
        activity.contains { $0.state.active && ($0.seasons.isEmpty || $0.seasons.contains(id)) }
    }

    private func availableSeasons(_ title: RequestTitle) -> Set<Int> {
        let accessible = Set(films.compactMap(\.seasonNumber))
        return Set(title.seasons.filter { !$0.held && !reserved($0.id) && $0.count > 0 && !accessible.contains($0.id) }.map(\.id))
    }

    private var canRequest: Bool {
        guard checked, !checking, model.ready, model.valid(library), !item.held else { return false }
        switch item.kind {
        case .movie: return films.isEmpty && !activity.contains(where: { $0.state.active })
        case .tv: return !selected.isEmpty && selected.isSubset(of: availableSeasons(item))
        case .audiobook: return recordings.exact.isEmpty && !activity.contains(where: { $0.state.active })
        }
    }

    var body: some View {
        List {
            if model.valid(library) {
                Section {
                    RequestTitleLabel(item: item, state: status?.state, seasons: status?.seasons ?? [])
                    if item.kind == .audiobook { bookFacts }
                }
                if checking { ProgressView("Checking library…") }
                if !checking && checked {
                    switch item.kind {
                    case .tv: seasons
                    case .movie: movie
                    case .audiobook: copies
                    }
                }
                if let problem = issue ?? model.problem { Text(problem.message) }
                if submitting { ProgressView("Sending request…") }
                else if preparing { ProgressView("Checking requests…") }
                else if canRequest {
                    Button { prepare() } label: { Label("Request", systemImage: "plus.circle") }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("request.review")
                } else if !checking && checked && !hasSelectedPlayback && (item.held || status?.state.active == true) {
                    if status?.state == .uncertain {
                        Text("The server may have received this request. Check the status before trying again.")
                    } else if status?.state == .complete || item.held {
                        Text("This version isn’t available in your library yet.")
                    }
                }
                Button { cycle = UUID() } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                    .disabled(submitting || checking || preparing)
                    .accessibilityIdentifier("request.refresh")
            } else {
                Text("This connection is no longer available.")
            }
        }
        .navigationTitle(Text(verbatim: item.title))
        .task(id: cycle) { await refresh() }
        .onChange(of: scene) { if scene == .active && !submitting { cycle = UUID() } }
        .onChange(of: model.valid(library)) {
            if !model.valid(library) { preparation?.cancel(); review = nil; choosing = nil; selected = []; model.clear() }
        }
        .onDisappear { preparation?.cancel(); preparing = false }
        .alert("Send Request?", isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } }),
               presenting: review) { value in
            Button("Request") { submit(value) }
            Button("Cancel", role: .cancel) { Task { await model.client?.cancel(value) } }
        } message: { value in
            Text(verbatim: summary(value))
        }
        .confirmationDialog("Play a Different Edition?", isPresented: Binding(
            get: { choosing != nil }, set: { if !$0 { choosing = nil } }), titleVisibility: .visible,
            presenting: choosing) { book in
                Button("Play") { start(book) }
                Button("Cancel", role: .cancel) {}
            } message: { book in Text(verbatim: bookDescription(book)) }
    }

    @ViewBuilder private var bookFacts: some View {
        if item.narrator == nil { Text("Narrator unknown").foregroundStyle(.secondary) }
        if let language = item.language {
            LabeledContent("Language", value: locale.localizedString(forLanguageCode: language) ?? language)
        } else { Text("Language unknown").foregroundStyle(.secondary) }
        if let abridged = item.abridged {
            if abridged { Text("Abridged") } else { Text("Unabridged") }
        } else { Text("Abridgement unknown").foregroundStyle(.secondary) }
        if let minutes = item.minutes, (1...999999).contains(minutes) {
            LabeledContent("Duration", value: Duration.seconds(minutes * 60).formatted(.time(pattern: .hourMinute)))
        }
    }

    private var hasSelectedPlayback: Bool {
        if item.kind == .audiobook { return !recordings.exact.isEmpty }
        if item.kind == .tv, let status, !status.seasons.isEmpty {
            return films.contains { film in film.seasonNumber.map(status.seasons.contains) ?? false }
        }
        return !films.isEmpty
    }

    @ViewBuilder private var copies: some View {
        ForEach(Array(recordings.exact.enumerated()), id: \.element.id) { index, book in
            Button { start(book) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Label(book.progress?.resume ?? 0 > 0 ? "Continue Listening" : "Play", systemImage: "play.fill")
                    Text(verbatim: bookDescription(book)).font(.caption).foregroundStyle(.secondary)
                }
            }.disabled(playback.choice != nil).accessibilityIdentifier("request.play." + String(index))
        }
        if !recordings.alternatives.isEmpty {
            Section("Other editions in your library") {
                ForEach(recordings.alternatives) { book in
                    Button { choosing = book } label: { Text(verbatim: bookDescription(book)) }
                        .disabled(playback.choice != nil)
                }
            }
        }
    }

    private func bookDescription(_ book: Audiobook) -> String {
        [book.title, book.narrator, book.language, book.abridged.map { locale.label($0 ? "Abridged" : "Unabridged") },
         Duration.seconds(book.duration).formatted(.time(pattern: .hourMinute))]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func start(_ book: Audiobook) {
        guard model.valid(library), checked, audio.catalogueIssue == nil,
              audio.connection?.connection == model.target.id, audio.listed(book), playback.choice == nil else { return }
        audio.start(book)
    }

    @ViewBuilder private var movie: some View {
        ForEach(Array(films.enumerated()), id: \.element.id) { index, film in
            playButton(film, id: "request.play." + String(index))
        }
    }

    @ViewBuilder private var seasons: some View {
        let list = films
        Section("Seasons") {
            ForEach(item.seasons.filter { $0.id > 0 }) { season in
                seasonRow(season, episodes: list)
            }
        }
        if let specials = item.seasons.first(where: { $0.id == 0 }) {
            Section("Specials") { seasonRow(specials, episodes: list) }
        }
        if item.seasons.isEmpty { Text("No seasons available") }
    }

    @ViewBuilder private func seasonRow(_ season: RequestTitle.Season, episodes: [Film]) -> some View {
        let local = episodes.filter { $0.seasonNumber == season.id }.sorted { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }
        let selectedSeason = status?.seasons.contains(season.id) == true
        let selectable = local.isEmpty && !season.held && !reserved(season.id) && season.count > 0 && !item.held
        Button {
            if !local.isEmpty { activeSeason = activeSeason == season.id ? nil : season.id }
            else if selectable {
                if selected.contains(season.id) { selected.remove(season.id) }
                else { selected.insert(season.id) }
            }
        } label: {
            HStack {
                if season.id == 0 { Text("Specials") } else { Text("Season \(season.id)") }
                Spacer()
                if !local.isEmpty {
                    if RequestAvailability.access(season, in: local) == .partial { Text("Partially available") }
                    else { Text("Available") }
                    Image(systemName: "chevron.down").accessibilityHidden(true)
                } else if selected.contains(season.id) {
                    Image(systemName: "checkmark").accessibilityLabel("Selected")
                } else if reserved(season.id) || season.held { Text("Requested") }
                else if !selectable { Text("Unavailable") }
            }
        }
        .disabled((local.isEmpty && !selectable) || preparing || submitting)
        .accessibilityIdentifier("request.season." + String(season.id))
        if activeSeason == season.id || (activeSeason == nil && selectedSeason) {
            ForEach(Array(local.enumerated()), id: \.element.id) { index, film in
                playButton(film, id: (selectedSeason ? "request.play." : "request.episode.\(season.id).") + String(index))
            }
        }
    }

    private func playButton(_ film: Film, id: String) -> some View {
        Button {
            guard model.valid(library), films.contains(where: { $0.id == film.id }),
                  let account = library.account(for: film), account.id == model.target.id else { return }
            // Only the Sources sheet covers the root video surface. A search
            // or series route stays on its current selection for Back.
            model.revealVideo?()
            playback.play(.film(film, account))
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                if film.position > 0 { Label("Resume", systemImage: "play.fill") }
                else { Label("Play", systemImage: "play.fill") }
                Text(verbatim: film.isEpisode ? film.subtitle : film.name).font(.callout)
            }
        }.disabled(playback.choice != nil).accessibilityIdentifier(id)
    }

    private func refresh() async {
        guard model.valid(library), !submitting else { return }
        let version = cycle
        checking = true
        issue = nil
        checked = false
        defer { if version == cycle { checking = false } }
        do {
            await model.load(library)
            guard !Task.isCancelled, version == cycle, model.valid(library) else { return }
            if let client = model.client, model.ready {
                let current = try await client.detail(hit)
                guard !Task.isCancelled, version == cycle, model.valid(library) else { return }
                resolved = hit.kind == .audiobook ? (status?.item ?? current) : current
            }
            try await scan()
            guard !Task.isCancelled, version == cycle, model.valid(library) else { return }
            checked = true
            if item.kind == .tv { selected.formIntersection(availableSeasons(item)) }
        } catch { if !Task.isCancelled && version == cycle { issue = .problem(error) } }
    }

    private func scan() async throws {
        guard model.valid(library) else { throw RequestFailure.changed }
        let id = model.target.id
        if item.kind == .audiobook {
            await audio.refresh(force: true)
            guard audio.catalogueIssue == nil, !audio.refreshing, audio.connection?.connection == id else {
                throw RequestFailure.unavailable
            }
        } else {
            await library.refresh(connection: id)
            guard !library.busy.contains(id), library.failures[id] == nil, library.libraries[id]?.metadata != nil else {
                throw RequestFailure.unavailable
            }
        }
        try Task.checkCancellation()
        guard model.valid(library) else { throw RequestFailure.changed }
    }

    private func prepare() {
        guard canRequest, !preparing, !submitting, let client = model.client else { return }
        preparing = true
        issue = nil
        let scope = selected
        preparation = Task {
            defer { if !Task.isCancelled { preparing = false } }
            do {
                try await scan()
                guard canRequest, scope == selected else { throw RequestFailure.changed }
                let value = try await client.review(item, seasons: scope)
                if !Task.isCancelled, model.valid(library), scope == selected { review = value }
            } catch { if !Task.isCancelled { issue = .problem(error) } }
        }
    }

    private func submit(_ value: RequestReview) {
        guard canRequest, !submitting, let client = model.client else { return }
        submitting = true
        Task {
            defer { submitting = false }
            do {
                try await scan()
                guard canRequest, selected == value.seasons else { throw RequestFailure.changed }
                let row = try await client.submit(value)
                guard model.valid(library) else { return }
                model.record(row)
                lastSubmission = row
                selected = []
                activeSeason = nil
            } catch {
                guard model.valid(library) else { return }
                issue = .problem(error)
                await model.load(library)
            }
        }
    }

    private func summary(_ value: RequestReview) -> String {
        let edition = [value.item.title, value.item.year].compactMap { $0 }.joined(separator: " · ")
        var lines = [edition, model.pair.service.rawValue + " · " + model.pair.name]
        if let author = value.item.author { lines.append(author) }
        if let narrator = value.item.narrator { lines.append(narrator) }
        if let language = value.item.language { lines.append(locale.localizedString(forLanguageCode: language) ?? language) }
        if let abridged = value.item.abridged { lines.append(locale.label(abridged ? "Abridged" : "Unabridged")) }
        if let minutes = value.item.minutes, (1...999999).contains(minutes) {
            lines.append(Duration.seconds(minutes * 60).formatted(.time(pattern: .hourMinute)))
        }
        if !value.seasons.isEmpty {
            lines.append(locale.label("Seasons") + " " + value.seasons.sorted().map(String.init).joined(separator: ", "))
        }
        if let remaining = value.remaining { lines.append(locale.label("Requests remaining") + " " + String(remaining)) }
        lines.append(locale.label("The service may start processing this request immediately."))
        return lines.joined(separator: "\n")
    }
}
#endif
