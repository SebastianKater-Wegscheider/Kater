#if !os(tvOS)
    import MediaCore
    import SwiftUI

    private struct Listing: Identifiable {
        let channel: Channel
        let show: Programme
        var id: String { channel.id + "/" + String(show.start.timeIntervalSince1970) }
    }

    struct TVGuide: View {
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        @Environment(Playback.self) private var playback
        @Environment(\.dynamicTypeSize) private var type
        let selection: GuideSelection
        var preview = false
        var embedded = false
        @State private var now = Date()
        private var date: Date? {
            get { selection.guideDate }
            nonmutating set { selection.guideDate = newValue }
        }
        @State private var matches: [StationIndex.Match] = []
        private struct SearchRequest: Hashable {
            let query: String
            let revision: UUID
            let count: Int
            let scope: String
        }
        @State private var completedSearch: SearchRequest?
        @State private var detail: Listing?
        @State private var pending: Channel?
        @State private var sample: [Channel] = []
        private let gutter: CGFloat = 88
        private var useList: Bool { selection.guideList || type.isAccessibilitySize }
        private var query: String { selection.guideSearch.trimmingCharacters(in: .whitespacesAndNewlines) }

        var body: some View {
            @Bindable var selection = selection
            let stations = preview ? sample : selection.channels(in: library)
            let request = SearchRequest(
                query: query, revision: library.stations.revision, count: stations.count, scope: library.live.scope)
            let end = (preview ? sample.first?.programmes.last?.end : library.stations.end) ?? now
            GeometryReader { bounds in
                let columns = max(2, min(8, Int((bounds.size.width - gutter - 24) / 88)))
                let window = GuideWindow(at: max(date ?? now, now), columns: columns)
                VStack(spacing: 0) {
                    if query.isEmpty {
                        controls(window, until: end)
                        if !useList {
                            HStack(spacing: 0) {
                                Text("Channel").frame(width: gutter, alignment: .leading)
                                ForEach(window.ticks, id: \.self) { time in
                                    Text(time, style: .time).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                                .padding(.horizontal, 12).padding(.bottom, 8)
                        }
                    }
                    Divider()
                    if stations.isEmpty {
                        ContentUnavailableView("No channels", systemImage: "tv")
                    } else if query.isEmpty, !useList {
                        grid(stations, window: window)
                    } else {
                        agenda(stations, window: window, request: request)
                            .id(request)
                    }
                }
            }
            .navigationTitle(preview ? "Sample Guide" : embedded ? "Live TV" : "TV Guide")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $selection.guideSearch, prompt: "Channels and programmes")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if !type.isAccessibilitySize && query.isEmpty {
                        Button {
                            selection.guideList.toggle()
                        } label: {
                            Label(
                                selection.guideList ? "Timeline" : "List",
                                systemImage: selection.guideList ? "calendar.day.timeline.left" : "list.bullet")
                        }.accessibilityIdentifier("guide.layout")
                    }
                    Button("Now") {
                        date = nil
                        selection.guideSearch = ""
                        now = Date()
                    }
                    .accessibilityIdentifier("guide.now")
                }
            }
            .sheet(
                item: $detail,
                onDismiss: {
                    if let pending {
                        self.pending = nil
                        tune(pending, stations: stations)
                    }
                }
            ) { listing in
                ProgrammeInfo(listing: listing, preview: preview, now: now) {
                    pending = listing.channel
                    detail = nil
                }
                #if os(iOS)
                    .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
                    .presentationDragIndicator(.visible)
                #else
                    .frame(width: 440, height: 440)
                #endif
            }
            .task(id: SearchRefresh(request, at: request.query.isEmpty ? nil : now)) {
                do {
                    if completedSearch != request {
                        completedSearch = nil
                        matches = []
                        guard !request.query.isEmpty else { return }
                        try await Task.sleep(for: .milliseconds(170))
                    }
                    let index = preview ? StationIndex(sample) : library.stations
                    let found = try await index.search(request.query, in: stations, now: now, includeChannelSchedule: true)
                    try Task.checkCancellation()
                    matches = found
                    completedSearch = request
                } catch {}
            }
            .task {
                while !Task.isCancelled {
                    now = .now
                    if preview, (sample.first?.programmes.last?.end ?? .distantPast) <= now {
                        sample = GuidePreview.channels(at: now)
                    }
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        }

        private func tune(_ station: Channel, stations: [Channel]) {
            guard !preview, let current = library.stations[station.id] else { return }
            selection.tune(current, within: stations, library: library, playback: playback)
        }

        private func controls(_ window: GuideWindow, until end: Date) -> some View {
            HStack {
                Button {
                    moveBack(window)
                } label: {
                    Label("Earlier", systemImage: "chevron.left").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.disabled(window.start <= now).accessibilityIdentifier("guide.earlier")
                Spacer(minLength: 0)
                Menu {
                    Button("Now") { date = nil }
                    let evening = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: now)
                    if let evening, evening > now, evening < end {
                        Button("Tonight at \(evening.formatted(.dateTime.hour().minute().locale(locale)))") { date = evening }
                    }
                    ForEach(Array(stride(from: 3, through: 48, by: 3)), id: \.self) { hour in
                        let time = GuideWindow(at: now, columns: 1).start.addingTimeInterval(Double(hour) * 3600)
                        if time < end {
                            Button(time.formatted(.dateTime.weekday().hour().minute().locale(locale))) { date = time }
                        }
                    }
                } label: {
                    let day = window.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
                    Text("\(day) · \(window.start.formatted(.dateTime.hour().minute().locale(locale)))")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down").font(.caption)
                }.accessibilityLabel("Jump to time").accessibilityValue(window.start.formatted(.dateTime.locale(locale)))
                Spacer(minLength: 0)
                Button {
                    date = window.end
                } label: {
                    Label("Later", systemImage: "chevron.right").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.disabled(window.end >= end).accessibilityIdentifier("guide.later")
            }.padding(.horizontal, 8).padding(.vertical, 4)
        }

        private func moveBack(_ window: GuideWindow) {
            let earlier = window.start.addingTimeInterval(-window.end.timeIntervalSince(window.start))
            date = earlier > now ? earlier : nil
        }

        private func grid(_ stations: [Channel], window: GuideWindow) -> some View {
            @Bindable var selection = selection
            return ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(stations) { station in
                            HStack(spacing: 0) {
                                Button {
                                    if preview {
                                        if let show = station.current(at: window.start) {
                                            detail = Listing(channel: station, show: show)
                                        }
                                    } else {
                                        tune(station, stations: stations)
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        StationMark(channel: station)
                                        Text(station.name).font(.caption.weight(.semibold)).lineLimit(2)
                                    }.frame(width: gutter - 8, height: 88).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityLabel(station.name)
                                    .accessibilityHint(preview ? "Programme details" : "Watch live")
                                    .accessibilityIdentifier("station." + station.name)
                                    .accessibilityAddTraits(station.id == selection.lastChannel ? .isSelected : [])
                                    .frame(width: gutter, alignment: .leading)
                                timeline(station, window: window)
                            }.frame(height: 92)
                        }
                    }.scrollTargetLayout().padding(.horizontal, 12)
                }
                .scrollPosition(id: $selection.guideRow, anchor: .top)
                .task(id: library.live.scope) {
                    guard embedded, selection.guideRow == nil,
                        let target = library.live.positions[library.live.scope],
                        stations.contains(where: { $0.id == target }) else { return }
                    await Task.yield()
                    if !Task.isCancelled { reader.scrollTo(target, anchor: .top) }
                }
                .onChange(of: playback.choice != nil) { _, playing in
                    if !playing, let id = playback.selectedChannelID {
                        selection.lastChannel = id
                        reader.scrollTo(id)
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 35).onEnded { value in
                        let delta = value.translation
                        guard abs(delta.width) > abs(delta.height) * 1.6 else { return }
                        if delta.width > 0 {
                            moveBack(window)
                        } else if (preview ? sample.first?.programmes.last?.end : library.stations.end) ?? now
                            > window.end
                        {
                            date = window.end
                        }
                    })
            }
        }

        private func timeline(_ station: Channel, window: GuideWindow) -> some View {
            let slots = window.slots(station.programmes)
            return GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .topLeading) {
                    if slots.isEmpty {
                        Text("No listings").font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12)).padding(.vertical, 4)
                    }
                    ForEach(slots) { slot in
                        let show = slot.show
                        let live = show.start <= now && now < show.end
                        let space = max(1, width * slot.width - 4)
                        Button {
                            detail = Listing(channel: station, show: show)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                if space > 65 {
                                    Text(show.start, style: .time).font(.caption).lineLimit(1)
                                        .foregroundStyle(.primary.opacity(0.75))
                                }
                                if space > 38 {
                                    Text(show.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                            }.padding(.horizontal, min(10, space / 5))
                                .frame(width: space, height: 84, alignment: .leading)
                                .background(
                                    live ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1),
                                    in: .rect(cornerRadius: 12)
                                )
                                .clipped().contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(
                                "\(station.name), \(show.title), \(show.start.formatted(.dateTime.hour().minute().locale(locale)))"
                            )
                            .accessibilityIdentifier("show." + show.title)
                            .offset(x: slot.leading * width, y: 4)
                    }
                    if window.start <= now && now < window.end && !slots.isEmpty {
                        Capsule().fill(.red).frame(width: 3, height: 10)
                            .offset(x: width * window.fraction(now), y: 80).allowsHitTesting(false)
                    }
                }
            }
        }

        private func agenda(_ stations: [Channel], window: GuideWindow, request: SearchRequest) -> some View {
            let term = request.query
            let snapshot = completedSearch == request ? matches : []
            let results = term.isEmpty ? stations : snapshot.map(\.channel)
            return ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(results.indexedRows, id: \.element.id) { index, station in
                        VStack(alignment: .leading, spacing: 10) {
                            let shows =
                                term.isEmpty ? window.slots(station.programmes).map(\.show) : snapshot[index].shows
                            Text(station.name).font(.headline)
                            if !preview {
                                Button {
                                    tune(station, stations: stations)
                                } label: {
                                    Label("Watch \(station.name) live", systemImage: "play.fill")
                                }
                            }
                            ForEach(shows, id: \.self) { show in
                                Button {
                                    detail = Listing(channel: station, show: show)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text((show.start..<show.end).formatted(.interval.day().month().year().hour().minute().locale(locale)))
                                            .font(.subheadline).foregroundStyle(.secondary)
                                        Text(show.title).font(.headline)
                                    }
                                }.buttonStyle(.plain).accessibilityIdentifier("show." + show.title)
                            }
                            if shows.isEmpty { Text("No listings").foregroundStyle(.secondary) }
                            Divider()
                        }
                    }
                }.padding()
            }.scrollDismissesKeyboard(.immediately)
                .overlay {
                    if !term.isEmpty && completedSearch != request {
                        ProgressView()
                    } else if results.isEmpty {
                        ContentUnavailableView.search(text: term)
                    }
                }
        }
    }

    private struct ProgrammeInfo: View {
        @Environment(\.locale) private var locale
        @Environment(\.dismiss) private var dismiss
        let listing: Listing
        let preview: Bool
        let now: Date
        let watch: () -> Void

        var body: some View {
            let show = listing.show
            let live = show.start <= now && now < show.end
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            StationMark(channel: listing.channel)
                            VStack(alignment: .leading) {
                                Text(listing.channel.name).font(.headline)
                                if let category = show.category {
                                    Text(category).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text(show.title).font(.title2.bold())
                        if let subtitle = show.subtitle { Text(subtitle).font(.headline) }
                        Text((show.start..<show.end).formatted(.interval.day().month().year().hour().minute().locale(locale)))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if live {
                            ProgressView(value: show.fraction(at: now)).accessibilityLabel("Programme progress")
                            if !preview {
                                Button(action: watch) {
                                    Label("Watch live", systemImage: "play.fill").font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 34)
                                }.playbackButtonStyle(prominent: true).accessibilityIdentifier("guide.watch")
                            }
                        }
                        if let summary = show.summary { Text(summary).lineSpacing(3) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }
                .navigationTitle(
                    preview ? "Sample Programme" : live ? "On Now" : show.start > now ? "Upcoming" : "Ended"
                )
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("guide.done")
                    }
                }
            }
        }
    }
#endif
