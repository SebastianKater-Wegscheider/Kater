#if os(tvOS)
    import MediaCore
    import SwiftUI

    /// The tab sidebar takes Left before a nested grid can page back.
    /// Keep the browser mounted for the return trip, outside the focus tree.
    @MainActor @Observable
    final class TVGuideRoute {
        var selection: GuideSelection? {
            didSet { (selection ?? oldValue)?.now = .now }
        }
        var group = ""
    }

    struct TVGuideLayer: ViewModifier {
        @State private var route = TVGuideRoute()

        func body(content: Content) -> some View {
            let open = route.selection != nil
            ZStack {
                content.environment(route)
                    .disabled(open).accessibilityHidden(open).opacity(open ? 0 : 1)
                if let selection = route.selection {
                    RemoteGuide(selection: selection, group: route.group)
                        .background(Color.black.ignoresSafeArea())
                        .onExitCommand { route.selection = nil }
                }
            }
        }
    }

    extension GuideSelection {
        // A channel change during playback takes priority. A previous group
        // can leave either identifier outside the current list.
        func stationToRestore(in stations: [Channel], playback: Playback) -> String? {
            guard let lastChannel else { return nil }
            if let tuned = playback.selectedChannelID, tuned != lastChannel,
                stations.contains(where: { $0.id == tuned }) { return tuned }
            return stations.contains(where: { $0.id == lastChannel }) ? lastChannel : nil
        }
    }

    private struct RemoteGuide: View {
        private func earlier(_ window: GuideWindow) {
            let time = window.start.addingTimeInterval(-window.end.timeIntervalSince(window.start))
            selection.guideDate = time > now ? time : nil
        }
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        @Environment(Playback.self) private var playback
        let selection: GuideSelection
        let group: String
        @FocusState private var focused: String?
        @State private var entered = false
        private var now: Date { selection.now }

        private var nextChange: Date? {
            guard let focused, let station = library.stations[focused],
                  let change = station.current(at: now)?.end ?? station.next(at: now)?.start,
                  change.timeIntervalSince(now) <= 30 else { return nil }
            return change
        }
        @State private var searching = false
        @FocusState private var searchFocus: Bool
        @FocusState private var findFocused: Bool
        @State private var query = ""
        @State private var matches = [StationIndex.Match]()
        private struct SearchRequest: Equatable {
            let query: String
            let revision: UUID
            let scope: String
        }
        @State private var completedSearch: SearchRequest?

        var body: some View {
            let options = selection.channels(in: library)
            let request = SearchRequest(query: query, revision: library.stations.revision, scope: library.live.scope)
            let snapshot = completedSearch == request ? matches : []
            let stations = query.isEmpty ? options : snapshot.map(\.channel)
            let window = GuideWindow(at: max(selection.guideDate ?? now, now), columns: 4)
            let later = (library.stations.end ?? now) > window.end
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 36) {
                    Text("TV Guide").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: group).font(.body).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        searching.toggle()
                        query = ""
                        searchFocus = searching
                    } label: {
                        Label(searching ? "Close search" : "Find a channel", systemImage: searching ? "xmark" : "magnifyingglass")
                            .labelStyle(.iconOnly)
                    }.accessibilityIdentifier("guide.search").focused($findFocused)
                    Button("Earlier") { earlier(window) }.disabled(window.start <= now)
                    Button("Now") {
                        selection.now = .now
                        selection.guideDate = nil
                        query = ""
                    }.accessibilityIdentifier("guide.now")
                    Button("Later") { selection.guideDate = window.end }.disabled(!later).accessibilityIdentifier("guide.later")
                }
                if searching {
                    LiveSearchField(prompt: "Channels and programmes", text: $query, identifier: "guide.query")
                        .focused($searchFocus)
                }
                if query.isEmpty {
                    HStack(spacing: 0) {
                        Text(window.start.formatted(.dateTime.weekday().day().month().locale(locale))).frame(
                            width: 350, alignment: .leading)
                        ForEach(window.ticks, id: \.self) { time in
                            Text(time, style: .time).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(.horizontal, 22)
                }
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(stations.enumerated(), id: \.element.id) { index, station in
                                Button {
                                    selection.tune(station, within: stations, library: library, playback: playback)
                                } label: {
                                    HStack(spacing: 0) {
                                        HStack {
                                            StationMark(channel: station)
                                            Text(station.name).font(.body.weight(.semibold)).lineLimit(2)
                                        }.frame(width: 350, alignment: .leading)
                                        if query.isEmpty {
                                            timeline(station, window: window)
                                        } else if let show = snapshot[index].shows.first ?? station.current(at: now) {
                                            Text(
                                                show.start.formatted(.dateTime.weekday().hour().minute().locale(locale)) + " · "
                                                    + show.title
                                            )
                                            .lineLimit(2)
                                        }
                                        Spacer(minLength: 0)
                                    }.frame(maxWidth: .infinity, minHeight: 100).padding(.horizontal, 22)
                                }
                                .buttonStyle(TVRowStyle())
                                .accessibilityIdentifier("station." + station.name)
                                .accessibilityHint("Watch this channel live")
                                .focused($focused, equals: station.id)
                                .id(station.id)
                                .onMoveCommand { direction in
                                    switch direction {
                                    case .left: earlier(window)
                                    case .right where later: selection.guideDate = window.end
                                    default: break
                                    }
                                }
                            }
                        }.padding(.vertical, 24)
                    }.scrollClipDisabled()
                        .overlay {
                            if !query.isEmpty && completedSearch != request {
                                ProgressView().accessibilityLabel("Searching…")
                            } else if stations.isEmpty {
                                if query.isEmpty { ContentUnavailableView("No channels", systemImage: "tv") }
                                else { ContentUnavailableView.search(text: query) }
                            }
                        }
                        .task(id: playback.choice != nil) {
                            guard playback.choice == nil else { return }
                            let previous = selection.guideRow.flatMap { id in stations.first { $0.id == id }?.id }
                            let target = (entered ? nil : previous) ?? selection.stationToRestore(in: stations, playback: playback)
                                ?? stations.first?.id
                            if let target {
                                selection.lastChannel = target
                                reader.scrollTo(target, anchor: .center)
                            }
                            // Wait for the navigation stack to become focusable after the dismissal.
                            try? await Task.sleep(for: .milliseconds(260))
                            guard !Task.isCancelled, playback.choice == nil else { return }
                            entered = true
                            if let target { focused = target }
                            else if !searching { findFocused = true }
                        }
                }
                .onChange(of: focused) { _, id in
                    if entered, let id, query.isEmpty, playback.choice == nil {
                        selection.guideRow = id
                        selection.lastChannel = id
                    }
                }
                if let id = focused, let station = library.stations[id] {
                    let current = station.current(at: now)?.title ?? locale.label("No listings")
                    Text("Watch live · \(station.name) · \(current)").font(.callout).lineLimit(1).padding(.top, 14)
                }
            }
            .padding(.top, 52)
            .task(id: SearchRefresh(request, at: request.query.isEmpty ? nil : now)) {
                do {
                    if completedSearch != request {
                        completedSearch = nil
                        matches = []
                        guard !request.query.isEmpty else { return }
                        try await Task.sleep(for: .milliseconds(150))
                    }
                    let found = try await library.stations.search(request.query, in: options, now: now)
                    try Task.checkCancellation()
                    matches = found
                    completedSearch = request
                } catch {}
            }
            .task(id: nextChange) {
                // The browser keeps ticking underneath. Wake at the focused
                // programme's edge too, including a gap before the next listing.
                guard let nextChange else { return }
                let delay = nextChange.timeIntervalSinceNow
                if delay > 0 { try? await Task.sleep(for: .seconds(min(delay, 30))) }
                if !Task.isCancelled { selection.now = .now }
            }
        }

        private func timeline(_ station: Channel, window: GuideWindow) -> some View {
            let slots = window.slots(station.programmes)
            return GeometryReader { bounds in
                ZStack(alignment: .leading) {
                    if slots.isEmpty { Text("No listings").foregroundStyle(.secondary).frame(height: 82) }
                    ForEach(slots) { slot in
                        let live = slot.show.start <= now && now < slot.show.end
                        let width = max(1, bounds.size.width * slot.width - 6)
                        Text(slot.show.title).font(.body).lineLimit(2).padding(.horizontal, min(12, width / 5))
                            .frame(width: width, height: 82, alignment: .leading).clipped()
                            .background(
                                Color.primary.opacity(live ? 0.13 : 0.055), in: .rect(cornerRadius: 12)
                            )
                            .offset(x: slot.leading * bounds.size.width)
                    }
                }
            }.frame(height: 96)
        }
    }
#endif
