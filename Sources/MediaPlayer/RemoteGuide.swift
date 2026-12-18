#if os(tvOS)
    import MediaCore
    import SwiftUI

    /// Keep one focusable target per station. The timeline moves in two-hour
    /// pages without losing the station when the remote moves left or right.
    struct RemoteGuide: View {
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        @Environment(Playback.self) private var playback
        @FocusState private var focused: String?
        @State private var now = Date()
        @State private var offset = 0
        @State private var query = ""
        @State private var matches = [StationIndex.Match]()
        private struct SearchRequest: Equatable {
            let query: String
            let revision: UUID
            let scope: String
            let minute: Int
        }
        let selection: GuideSelection

        var body: some View {
            let options = selection.channels(in: library)
            let snapshot = matches
            let stations = query.isEmpty ? options : snapshot.map(\.channel)
            let window = GuideWindow(at: now.addingTimeInterval(Double(offset) * 7200), columns: 4)
            let later = (library.stations.end ?? now) > window.end
            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 36) {
                    Text("TV Guide").font(.title2.bold())
                    Spacer()
                    Button("Earlier") { offset -= 1 }.disabled(offset == 0)
                    Button("Now") {
                        offset = 0
                        query = ""
                    }.accessibilityIdentifier("guide.now")
                    Button("Later") { offset += 1 }.disabled(!later).accessibilityIdentifier("guide.later")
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
                        LazyVStack(spacing: 30) {
                            ForEach(stations.enumerated(), id: \.element.id) { index, station in
                                Button {
                                    selection.tune(station, within: stations, library: library, playback: playback)
                                } label: {
                                    HStack(spacing: 0) {
                                        HStack {
                                            StationMark(channel: station)
                                            Text(station.name).font(.headline).lineLimit(2)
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
                                .buttonStyle(.card)
                                .accessibilityIdentifier("station." + station.name)
                                .accessibilityHint("Watch this channel live")
                                .focused($focused, equals: station.id)
                                .id(station.id)
                                .onMoveCommand { direction in
                                    switch direction {
                                    case .left: offset = max(0, offset - 1)
                                    case .right where later: offset += 1
                                    default: break
                                    }
                                }
                            }
                        }.padding(.vertical, 24)
                    }.scrollClipDisabled()
                        .task(id: playback.choice != nil) {
                            guard playback.choice == nil, let id = selection.lastChannel else { return }
                            let target = playback.selectedChannelID ?? id
                            guard stations.contains(where: { $0.id == target }) else { return }
                            selection.lastChannel = target
                            reader.scrollTo(target, anchor: .center)
                            // Wait for the navigation stack to become focusable after the dismissal.
                            try? await Task.sleep(for: .milliseconds(260))
                            if !Task.isCancelled, playback.choice == nil { focused = target }
                        }
                }
                if let id = focused, let station = library.stations[id] {
                    let current = station.current(at: now)?.title ?? locale.label("No listings")
                    Text("Watch live · \(station.name) · \(current)").font(.callout).lineLimit(1)
                }
            }
            .searchable(text: $query, prompt: "Channels and programmes")
            .task(
                id: SearchRequest(
                    query: query, revision: library.stations.revision, scope: library.live.scope, minute: Int(now.timeIntervalSince1970 / 60))
            ) {
                matches = []
                guard !query.isEmpty else { return }
                do {
                    try await Task.sleep(for: .milliseconds(150))
                    let result = try await library.stations.search(query, in: options, now: now)
                    try Task.checkCancellation()
                    matches = result
                } catch {}
            }
            .task {
                while !Task.isCancelled {
                    now = .now
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        }

        private func timeline(_ station: Channel, window: GuideWindow) -> some View {
            let slots = window.slots(station.programmes)
            return GeometryReader { bounds in
                ZStack(alignment: .leading) {
                    if slots.isEmpty { Text("No listings").foregroundStyle(.secondary) }
                    ForEach(slots) { slot in
                        let live = slot.show.start <= now && now < slot.show.end
                        let width = max(1, bounds.size.width * slot.width - 6)
                        Text(slot.show.title).font(.callout).lineLimit(2).padding(.horizontal, 12)
                            .frame(width: width, height: 96, alignment: .leading).clipped()
                            .background(
                                live ? Color.blue.opacity(0.27) : .secondary.opacity(0.13), in: .rect(cornerRadius: 12)
                            )
                            .offset(x: slot.leading * bounds.size.width)
                    }
                }
            }.frame(height: 96)
        }
    }
#endif
