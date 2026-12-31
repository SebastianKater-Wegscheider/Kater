import MediaCore
import SwiftUI

struct LiveBrowser: View {
    #if os(iOS)
        private var margins = BrowseLayout()
    #endif
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    let selection: GuideSelection
    let now: Date
    #if os(tvOS)
        @Environment(TVGuideRoute.self) private var route
        @FocusState private var guideFocused: Bool
        @State private var openedGuide = false
        private var guide: Bool { route.selection != nil }
    #else
        private var guide: Bool {
            get { selection.guideVisible }
            nonmutating set { selection.guideVisible = newValue }
        }
    #endif
    @State private var groups = false
    @State private var searching = false
    @State private var query = ""
    @State private var everywhere = true
    @State private var matches = StationIndex.LiveResults()
    @State private var complete: Lookup?
    @State private var top: String?
    @State private var showingScope: String?
    @FocusState private var focused: String?
    @FocusState private var searchFocus: Bool
    @FocusState private var railFocus: String?
    @State private var info: Channel?
    @State private var guideStart: String?
    @State private var wide = false
    @State private var columns = false

    private struct Lookup: Equatable {
        let term: String
        let scope: String
        let revision: UUID
        let stars: Set<String>?
        let recent: [String]?
    }

    private var scope: String { library.live.scope }
    private var lookup: Lookup {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = term.isEmpty || !everywhere ? scope : ""
        return Lookup(term: term, scope: key, revision: library.stations.revision,
            stars: key == LivePreferences.favourites || !term.isEmpty ? library.favouriteIDs : nil,
            recent: key == LivePreferences.recent ? library.live.recentIDs : nil)
    }

    private var title: String {
        switch scope {
        case LivePreferences.favourites: locale.label("Favourites")
        case LivePreferences.recent: locale.label("Recent")
        default: library.stations.visibleGroups.first { $0.id == scope }.map { library.groupTitle($0, locale: locale) }
            ?? locale.label("All channels")
        }
    }

    var body: some View {
        layout
            .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
            .sheet(isPresented: $groups) {
                NavigationStack {
                    rail
                        .navigationTitle("Channel groups")
                        .toolbar {
                            #if !os(tvOS)
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") { groups = false }
                                }
                            #endif
                        }
                }
                #if os(macOS)
                    .frame(minWidth: 380, minHeight: 450)
                #endif
            }
            .sheet(item: $info) { channel in
                LiveInfo(channel: channel, now: now, match: matches.programmes[channel.id])
            }
            .onChange(of: library.stations.revision, initial: true) { _, _ in
                if scope != "", scope != LivePreferences.favourites, scope != LivePreferences.recent,
                    !library.stations.visibleGroups.contains(where: { $0.id == scope }) {
                    choose("")
                }
                if selection.lastChannel == nil { selection.lastChannel = library.live.lastChannel }
            }
            .onChange(of: phase) { _, value in if value != .active { remember() } }
            .onDisappear { remember() }
    }

    @ViewBuilder private var layout: some View {
        #if os(tvOS)
            HStack(alignment: .top, spacing: 54) {
                rail.frame(width: 484).focusSection()
                browser(sidebar: true).focusSection()
            }
            .padding(.top, 16).background(Color.black.ignoresSafeArea())
        #else
            if wide && !type.isAccessibilitySize {
                #if os(macOS)
                    HSplitView {
                        rail.frame(minWidth: 215, idealWidth: 248, maxWidth: 360)
                        browser(sidebar: true).frame(minWidth: 340)
                    }
                #else
                    HStack(spacing: 0) {
                        rail.frame(width: 248)
                        Divider()
                        browser(sidebar: true)
                    }
                #endif
            } else {
                browser(sidebar: false)
            }
        #endif
    }

    private var rail: some View {
        LiveGroups(focus: $railFocus, choose: choose)
    }

    private func remember() {
        guard lookup.term.isEmpty, showingScope == scope, let top,
            library.stations[top] != nil, library.live.positions[scope] != top else { return }
        library.updateLive { $0.positions[scope] = top }
    }

    private func choose(_ key: String) {
        remember()
        groups = false
        searching = false
        query = ""
        if scope != key {
            selection.guideDate = nil
            selection.guideRow = nil
            #if !os(tvOS)
                selection.guideSearch = ""
            #endif
            top = nil
            library.updateLive { $0.scope = key }
        }
        #if os(tvOS)
            if !guide { focused = library.live.positions[key] ?? selection.channels(in: library).first?.id }
        #endif
    }

    private func browser(sidebar: Bool) -> some View {
        VStack(spacing: 0) {
            controls(sidebar: sidebar)
            #if os(tvOS)
                if !guide && !searching && !type.isAccessibilitySize {
                    HStack(spacing: 20) {
                        Text("Channel").frame(width: TVLayout.station, alignment: .leading)
                        Text("Now").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Next").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.82))
                    .padding(.leading, 42).padding(.trailing, 148).padding(.bottom, 8)
                    .accessibilityHidden(true)
                }
            #else
                Divider()
            #endif
            #if os(tvOS)
                results.onExitCommand {
                    railFocus = library.live.pinned.contains(scope) ? "pin/" + scope : scope
                }
            #else
                if guide { TVGuide(selection: selection, embedded: true) } else { results }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 635 } action: { columns = $0 }
        .onChange(of: guide) { _, showing in
            if showing {
                guideStart = selection.lastChannel
            } else if let id = selection.lastChannel, id != guideStart,
                selection.channels(in: library).contains(where: { $0.id == id }) {
                library.updateLive { $0.positions[scope] = id }
                top = id
                focused = id
            }
        }
    }

    private func controls(sidebar: Bool) -> some View {
        VStack(spacing: 6) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                if sidebar {
                    Text(title)
                        #if os(tvOS)
                            .font(.title3.bold())
                        #else
                            .font(.headline)
                        #endif
                        .lineLimit(2)
                } else {
                    Button { groups = true } label: {
                        HStack(spacing: 7) {
                            Text(title).font(.headline).lineLimit(type.isAccessibilitySize ? nil : 2)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("live.groups")
                }
                if !type.isAccessibilitySize { Spacer(minLength: 4) }
                HStack(spacing: 10) {
                    if !guide {
                        Button {
                            if !searching { remember() }
                            searching.toggle()
                            query = ""
                            everywhere = true
                            searchFocus = searching
                        } label: {
                            Label(searching ? "Close search" : "Find a channel", systemImage: searching ? "xmark" : "magnifyingglass")
                                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                        }.accessibilityIdentifier("live.search")
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                        #endif
                    }
                    Button {
                        if !guide { remember() }
                        #if os(tvOS)
                            openedGuide = true
                            route.group = title
                            route.selection = selection
                        #else
                            guide.toggle()
                        #endif
                        searching = false
                        query = ""
                    } label: {
                        Label(guide ? "Channels" : "Guide", systemImage: guide ? "list.bullet" : "calendar.day.timeline.left")
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
                            .frame(minHeight: 32)
                    }.playbackButtonStyle()
                        .accessibilityIdentifier(guide ? "guide.close" : "guide.open")
                        #if os(tvOS)
                            .focused($guideFocused)
                        #endif
                }.layoutPriority(1)
            }
            #if os(iOS)
                .frame(maxWidth: .infinity, alignment: .leading)
            #endif
            if searching {
                LiveSearchField(prompt: "Channels, groups and programmes", text: $query, identifier: "live.query")
                    .focused($searchFocus)
                #if !os(tvOS)
                    .task { searchFocus = true }
                #endif
                if !scope.isEmpty {
                    Picker("Search in", selection: $everywhere) {
                        Text("All channels").tag(true)
                        Text("This group").tag(false)
                    }.pickerStyle(.segmented).labelsHidden()
                }
            }
        }
        #if os(tvOS)
            .padding(.bottom, 28)
        #elseif os(iOS)
            .padding(.horizontal, margins.inset)
            .padding(.top, margins.top)
            .padding(.bottom, searching ? 9 : 8)
        #else
            .padding(.horizontal, 14).padding(.vertical, searching ? 9 : 4)
        #endif
    }

    private var groupMatches: some View {
        ScrollView(.horizontal) {
            LazyHStack {
                ForEach(matches.groups) { group in
                    Button { choose(group.id) } label: {
                        Label(library.groupTitle(group, locale: locale), systemImage: "folder").frame(minHeight: 40)
                    }.playbackButtonStyle()
                }
            }.padding(.horizontal, 12)
        }.scrollIndicators(.hidden).padding(.vertical, 8).id("live.matchingGroups")
    }

    private var results: some View {
        let request = lookup
        let channels = request.term.isEmpty ? selection.channels(in: library) : (complete == request ? matches.stations : [])
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !request.term.isEmpty, complete == request, !matches.groups.isEmpty {
                        groupMatches
                    }
                    ForEach(channels) { channel in
                        LiveStationRow(channel: channel, now: now, wide: columns, selected: selection.lastChannel == channel.id,
                            showGroup: scope.isEmpty || !request.term.isEmpty || scope == LivePreferences.recent ||
                                scope == LivePreferences.favourites,
                            heading: request.term.isEmpty ? library.stations.headings[channel.id] : nil,
                            match: request.term.isEmpty ? nil : matches.programmes[channel.id],
                            focus: $focused, details: { info = channel }) { stream in
                                remember()
                                var order = channels
                                if stream.id != channel.id, !order.contains(where: { $0.id == stream.id }),
                                    let offset = order.firstIndex(where: { $0.id == channel.id }) { order[offset] = stream }
                                selection.tune(stream, within: order, library: library, playback: playback)
                            }
                            .id(channel.id)
                    }
                }.scrollTargetLayout()
            }
            // Results can share station IDs with the underlying group. Keep
            // their scroll offset separate while preserving it across updates.
            .scrollPosition(id: request.term.isEmpty ? $top : .constant(nil), anchor: .top)
            .onScrollPhaseChange { _, phase in if request.term.isEmpty && phase == .idle { remember() } }
            .id(request.term.isEmpty)
            #if os(iOS)
                .scrollDismissesKeyboard(.immediately)
            #endif
            #if os(tvOS)
                .scrollClipDisabled()
                .contentMargins(.horizontal, 20)
            #endif
            .overlay {
                if !request.term.isEmpty && complete != request {
                    ProgressView()
                } else if channels.isEmpty && (request.term.isEmpty || matches.groups.isEmpty) {
                    if request.term.isEmpty && scope == LivePreferences.favourites {
                        ContentUnavailableView {
                            Label("No favourites yet", systemImage: "star")
                        } description: {
                            Text("Use the star next to a channel to add it here.")
                        }
                    } else if request.term.isEmpty {
                        ContentUnavailableView(scope == LivePreferences.recent ? "No recent channels" : "No channels",
                            systemImage: "tv")
                    } else { ContentUnavailableView.search(text: request.term) }
                }
            }
            .task(id: SearchRefresh(request, at: request.term.isEmpty ? nil : now)) {
                let changed = showingScope != scope
                showingScope = scope
                if request.term.isEmpty {
                    let returning = complete != nil
                    complete = nil
                    matches = .init()
                    let target = library.live.positions[scope]
                    if changed || returning || top == nil {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        if let target, channels.contains(where: { $0.id == target }) {
                            reader.scrollTo(target, anchor: .top)
                        } else if let first = channels.first {
                            reader.scrollTo(first.id, anchor: .top)
                        }
                    }
                } else {
                    do {
                        let refreshing = complete == request
                        if !refreshing { try await Task.sleep(for: .milliseconds(140)) }
                        let index = library.stations
                        let found = try await index.liveSearch(request.term, scope: request.scope,
                            preferences: library.live, favourites: request.stars ?? [], now: now)
                        try Task.checkCancellation()
                        matches = found
                        complete = request
                        guard !refreshing else { return }
                        await Task.yield()
                        if !Task.isCancelled {
                            if !found.groups.isEmpty { reader.scrollTo("live.matchingGroups", anchor: .top) }
                            else if let id = found.stations.first?.id { reader.scrollTo(id, anchor: .top) }
                        }
                    } catch {}
                }
            }
            #if os(tvOS)
                .task(id: guide || playback.choice != nil) {
                    guard playback.choice == nil, !guide else { return }
                    let returning = openedGuide
                    openedGuide = false
                    let id = selection.stationToRestore(in: channels, playback: playback)
                    if let id {
                        reader.scrollTo(id, anchor: .center)
                        selection.lastChannel = id
                    } else if !returning || !channels.isEmpty { return }
                    // Both the channel rows and the Guide button are disabled under the guide.
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled, !guide, playback.choice == nil else { return }
                    if let id { focused = id }
                    else if !searching { guideFocused = true }
                }
            #else
                .onChange(of: playback.choice != nil) { _, playing in
                    guard !playing, selection.lastChannel != nil, let id = playback.selectedChannelID,
                        channels.contains(where: { $0.id == id }) else { return }
                    if selection.lastChannel != id { reader.scrollTo(id, anchor: .center) }
                    selection.lastChannel = id
                    focused = id
                }
            #endif
        }
    }
}

private struct LiveStationRow: View {
    #if os(iOS)
        private var margins = BrowseLayout()
    #endif
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorSchemeContrast) private var contrast
    let channel: Channel
    let now: Date
    let wide: Bool
    let selected: Bool
    let showGroup: Bool
    let heading: String?
    let match: Programme?
    var focus: FocusState<String?>.Binding
    let details: () -> Void
    let tune: (Channel) -> Void

    @Environment(\.locale) private var locale
    private var detailColor: Color { .primary.opacity(contrast == .increased ? 0.9 : 0.72) }
    private var large: Bool { type.isAccessibilitySize }
    private var future: Programme? { match.flatMap { $0.start > now ? $0 : nil } }

    private var context: String {
        guard showGroup else { return "" }
        var values = [String]()
        if library.stations.liveGroups.count > 1 {
            values.append(library.groupTitle(LiveGroup(channel), locale: locale))
        }
        if library.ordered.filter({ !$0.source.isMediaServer }).count > 1,
            let source = library.account(for: channel) { values.append(source.label) }
        return values.joined(separator: " · ")
    }

    private var identity: some View {
        let label = library.live.original ? nil : library.stations.label(for: channel)
        return HStack(spacing: 6) {
            if selected {
                Image(systemName: "checkmark.circle.fill").font(.subheadline)
                    .accessibilityHidden(true)
            }
            Text(verbatim: label?.title ?? channel.name).font(.headline).lineLimit(large ? nil : 2)
            if let quality = label?.quality {
                Text(verbatim: quality.rawValue).font(.caption2.bold()).fixedSize()
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    @ViewBuilder private func programme(_ show: Programme?, upcoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let show {
                if upcoming {
                    Text(show.start, style: .time).font(.caption.monospacedDigit()).foregroundStyle(detailColor)
                } else {
                    HStack(spacing: 8) {
                        Text("Now").font(.caption.weight(.medium)).foregroundStyle(detailColor)
                        progress(show)
                    }
                }
                Text(verbatim: show.title).font(.subheadline).lineLimit(2)
            } else if !upcoming {
                Text("Guide unavailable").font(.subheadline).foregroundStyle(detailColor)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progress(_ show: Programme) -> some View {
        ProgressView(value: show.fraction(at: now)).progressViewStyle(.linear)
            .frame(width: 50).accessibilityLabel("Programme progress")
    }

    private func station(_ current: Programme?) -> some View {
        let split = wide && !large && future == nil
        let group = context
        return HStack(spacing: 12) {
            if !large { StationMark(channel: channel) }
            VStack(alignment: .leading, spacing: 4) {
                identity
                if let future {
                    Text(future.start.formatted(.dateTime.day().month().hour().minute().locale(locale)) + " · " + future.title)
                        .font(.subheadline).foregroundStyle(detailColor).lineLimit(large ? nil : 2)
                } else if !split {
                    if let current {
                        Text(verbatim: current.title).font(.subheadline).foregroundStyle(detailColor).lineLimit(large ? nil : 1)
                        if large { Text("Until \(Text(current.end, style: .time))").font(.subheadline) }
                    } else {
                        Text("Guide unavailable").font(.subheadline).foregroundStyle(detailColor)
                    }
                }
                if !group.isEmpty {
                    Text(verbatim: group).font(.caption).foregroundStyle(detailColor).lineLimit(large ? nil : 1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if split {
                programme(current, upcoming: false)
                programme(channel.next(at: now), upcoming: true)
            } else if !large, let current, future == nil {
                VStack(spacing: 5) {
                    Text(current.end, style: .time).font(.caption.monospacedDigit()).foregroundStyle(detailColor)
                    progress(current)
                }
            }
        }.multilineTextAlignment(.leading)
    }

    #if os(tvOS)
        private func tvStation(_ current: Programme?) -> some View {
            let label = library.live.original ? nil : library.stations.label(for: channel)
            let group = context
            let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 20))
            return layout {
                HStack(spacing: 14) {
                    if !large { StationMark(channel: channel) }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            if selected { Image(systemName: "checkmark.circle.fill").font(.caption) }
                            Text(verbatim: label?.title ?? channel.name)
                                .font(.body.weight(.semibold)).lineLimit(large ? nil : 2)
                            if let quality = label?.quality {
                                Text(verbatim: quality.rawValue).font(.caption2.bold()).fixedSize()
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(.primary.opacity(0.12), in: .rect(cornerRadius: 6))
                            }
                        }
                        if !group.isEmpty {
                            Text(verbatim: group).font(.caption).foregroundStyle(detailColor).lineLimit(1)
                        }
                    }
                }
                .frame(width: large ? nil : TVLayout.station, alignment: .leading)
                if let future {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(future.start.formatted(.dateTime.weekday().hour().minute().locale(locale)))
                            .font(.caption.monospacedDigit()).foregroundStyle(detailColor)
                        Text(verbatim: future.title).font(.body).lineLimit(large ? nil : 2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        if let current {
                            Text(verbatim: current.title).lineLimit(large ? nil : 2)
                            ProgressView(value: current.fraction(at: now)).progressViewStyle(.linear)
                                .tint(.primary).frame(maxWidth: 196).accessibilityLabel("Programme progress")
                        } else { Text("Guide unavailable").foregroundStyle(detailColor) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        if let next = channel.next(at: now) {
                            Text(next.start, style: .time).font(.caption.monospacedDigit()).foregroundStyle(detailColor)
                            Text(verbatim: next.title).lineLimit(large ? nil : 2)
                        } else if !large {
                            Color.clear.frame(height: 1).accessibilityHidden(true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.body).frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            .multilineTextAlignment(.leading)
        }
    #endif

    var body: some View {
        let saved = library.isFavourite(channel)
        let current = channel.current(at: now)
        let versions = library.stations.versions(of: channel)
        VStack(alignment: .leading, spacing: 0) {
            if let heading = LiveGroup(channel).distinctHeading(heading) {
                Text(heading).font(.subheadline.bold()).foregroundStyle(detailColor)
                    .padding(.vertical, 9).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 6) {
                Button { tune(channel) } label: {
                    #if os(tvOS)
                        tvStation(current).padding(.horizontal, 22).padding(.vertical, 10)
                    #else
                        station(current)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.vertical, 9).contentShape(Rectangle())
                    #endif
                }
                .focused(focus, equals: channel.id)
                .accessibilityIdentifier("channel." + channel.name)
                .accessibilityHint("Watch live")
                .accessibilityAction(named: "Programme details", details)
                .accessibilityAddTraits(selected ? .isSelected : [])
                #if os(tvOS)
                    .buttonStyle(TVRowStyle())
                #else
                    .buttonStyle(.plain)
                #endif
                .contextMenu {
                    Button(action: details) { Label("Programme details", systemImage: "info.circle") }
                    SaveForLaterButton(channel: channel)
                    if !versions.isEmpty {
                        Section("Watch another version") {
                            ForEach(versions) { stream in
                                Button(stream.name) { tune(stream) }
                            }
                        }
                    }
                    #if !os(tvOS)
                        if let show = (match.flatMap { $0.start > now ? $0 : nil } ?? channel.next(at: now)),
                            let account = library.account(for: channel), !library.isTemporary(account.id) {
                            Button { Task { await library.toggleReminder(channel, show) } } label: {
                                Label(library.reminder(channel, show) == nil ? "Remind me" : "Remove reminder", systemImage: "bell")
                            }
                        }
                    #endif
                }
                #if os(tvOS)
                    Spacer().frame(width: 14)
                #elseif os(macOS)
                    Button(action: details) { Label("Programme details", systemImage: "info.circle").labelStyle(.iconOnly) }
                        .buttonStyle(.plain)
                #endif
                Button { Task { await library.toggle(channel) } } label: {
                    Image(systemName: saved ? "star.fill" : "star")
                        #if os(tvOS)
                            .font(.body)
                        #else
                            .foregroundStyle(saved ? Color.accentColor : detailColor)
                            .frame(minWidth: 44, minHeight: 44)
                        #endif
                        .contentShape(Rectangle())
                }.accessibilityLabel(saved ? "Remove \(channel.name) from favourites" : "Add \(channel.name) to favourites")
                #if !os(tvOS)
                    .buttonStyle(.plain)
                #endif
            }
            #if !os(tvOS)
                Divider().padding(.leading, type.isAccessibilitySize ? 0 : 54)
            #endif
        }
        #if os(tvOS)
            .padding(.vertical, 10)
        #else
            #if os(iOS)
                .padding(.horizontal, margins.inset)
            #else
                .padding(.horizontal, 14)
            #endif
            .background(selected ? Color.primary.opacity(0.06) : Color.clear)
        #endif
    }
}

private struct LiveInfo: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    let channel: Channel
    let now: Date
    let match: Programme?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(channel.name).font(.headline)
                    if let account = library.account(for: channel) { Text(account.label) }
                    if !channel.group.isEmpty { Text(channel.group) }
                    SaveForLaterButton(channel: channel)
                }
                if let key = library.stations.family(of: channel) {
                    Section("Preferred version") {
                        ForEach(library.stations.versions(of: channel)) { version in
                            Button {
                                library.updateLive {
                                    $0.organisation.combine = true
                                    $0.organisation.overrides[key] = version.id
                                }
                            } label: {
                                HStack {
                                    Text(version.name)
                                    if library.live.organisation.overrides[key] == version.id { Image(systemName: "checkmark") }
                                }
                            }
                        }
                        Button("Use global preference") { library.updateLive { $0.organisation.overrides[key] = nil } }
                    }
                }
                if let match, match.start > now, match != channel.next(at: now) { programme(match, title: "Search result") }
                if let current = channel.current(at: now) { programme(current, title: "Now") }
                if let next = channel.next(at: now) { programme(next, title: "Next") }
                if channel.programmes.isEmpty { Text("Guide unavailable") }
            }
            .navigationTitle("Programme details")
            #if !os(tvOS)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
        }
        #if os(macOS)
            .frame(width: 440, height: 440)
        #endif
    }

    private func programme(_ show: Programme, title: LocalizedStringKey) -> some View {
        Section(title) {
            Text(show.title).font(.headline)
            Text((show.start..<show.end).formatted(.interval.hour().minute().locale(locale)))
            if let summary = show.summary { Text(summary) }
            SaveForLaterButton(channel: channel, show: show)
            #if !os(tvOS)
                if show.start > now, let account = library.account(for: channel), !library.isTemporary(account.id) {
                    Button(library.reminder(channel, show) == nil ? "Remind me" : "Remove reminder") {
                        Task { await library.toggleReminder(channel, show) }
                    }
                }
            #endif
        }
    }
}
