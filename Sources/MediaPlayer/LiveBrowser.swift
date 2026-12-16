import MediaCore
import SwiftUI

struct LiveBrowser: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var phase
    let selection: GuideSelection
    let now: Date
    @State private var guide = false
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

    private struct Lookup: Equatable {
        let term: String
        let scope: String
        let revision: UUID
        let stars: Set<String>?
        let recent: [String]?
        let minute: Int
    }

    private var scope: String { library.live.scope }
    private var lookup: Lookup {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = term.isEmpty || !everywhere ? scope : ""
        return Lookup(term: term, scope: key, revision: library.stations.revision,
            stars: key == LivePreferences.favourites || !term.isEmpty ? library.favouriteIDs : nil,
            recent: key == LivePreferences.recent ? library.live.recentIDs : nil,
            minute: term.isEmpty ? 0 : Int(now.timeIntervalSince1970 / 60))
    }

    private var title: String {
        switch scope {
        case LivePreferences.favourites: String(localized: "Favourites")
        case LivePreferences.recent: String(localized: "Recent")
        default: library.stations.visibleGroups.first { $0.id == scope }.map { library.groupTitle($0) }
            ?? String(localized: "All channels")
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
                rail.frame(width: 495).focusSection()
                browser(sidebar: true).focusSection()
            }.padding(.top, 16)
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
            Divider()
            if guide {
                #if os(tvOS)
                    RemoteGuide(selection: selection)
                        .padding(.top, 20)
                        .onExitCommand { guide = false }
                #else
                    TVGuide(selection: selection, embedded: true)
                #endif
            } else {
                results
                #if os(tvOS)
                    .onExitCommand {
                        railFocus = library.live.pinned.contains(scope) ? "pin/" + scope : scope
                    }
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                    Text(title).font(.headline).lineLimit(2)
                } else {
                    Button { groups = true } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "list.bullet.indent")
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
                        guide.toggle()
                        searching = false
                        query = ""
                    } label: {
                        Label(guide ? "Channels" : "Guide", systemImage: guide ? "list.bullet" : "calendar.day.timeline.left")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 32)
                    }.buttonStyle(.glass)
                        .accessibilityIdentifier(guide ? "guide.close" : "guide.open")
                }
            }
            if searching {
                TextField("Channels, groups and programmes", text: $query).focused($searchFocus)
                    .accessibilityIdentifier("live.query")
                #if !os(tvOS)
                    .textFieldStyle(.roundedBorder)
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
        #else
            .padding(.horizontal, 14).padding(.vertical, searching ? 9 : 4)
        #endif
    }

    private var groupMatches: some View {
        ScrollView(.horizontal) {
            LazyHStack {
                ForEach(matches.groups) { group in
                    Button { choose(group.id) } label: {
                        Label(library.groupTitle(group), systemImage: "folder").frame(minHeight: 40)
                    }.buttonStyle(.glass)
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
                        LiveStationRow(channel: channel, now: now, wide: wide, selected: selection.lastChannel == channel.id,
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
            .scrollPosition(id: $top, anchor: .top)
            .onScrollPhaseChange { _, phase in if phase == .idle { remember() } }
            #if os(iOS)
                .scrollDismissesKeyboard(.immediately)
            #endif
            #if os(tvOS)
                .scrollClipDisabled()
                .contentMargins(.horizontal, 24)
            #endif
            .overlay {
                if !request.term.isEmpty && complete != request {
                    ProgressView()
                } else if channels.isEmpty && (request.term.isEmpty || matches.groups.isEmpty) {
                    if request.term.isEmpty {
                        ContentUnavailableView(scope == LivePreferences.favourites ? "Star a channel to see it here" :
                            scope == LivePreferences.recent ? "No recent channels" : "No channels", systemImage: "tv")
                    } else { ContentUnavailableView.search(text: request.term) }
                }
            }
            .task(id: request) {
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
                        try await Task.sleep(for: .milliseconds(140))
                        let index = library.stations
                        let found = try await index.liveSearch(request.term, scope: request.scope,
                            preferences: library.live, favourites: request.stars ?? [], now: now)
                        try Task.checkCancellation()
                        matches = found
                        complete = request
                        await Task.yield()
                        if !Task.isCancelled {
                            if !found.groups.isEmpty { reader.scrollTo("live.matchingGroups", anchor: .top) }
                            else if let id = found.stations.first?.id { reader.scrollTo(id, anchor: .top) }
                        }
                    } catch {}
                }
            }
            .onChange(of: playback.choice != nil) { _, playing in
                guard !playing, selection.lastChannel != nil, let id = playback.selectedChannelID,
                    channels.contains(where: { $0.id == id }) else { return }
                if selection.lastChannel != id { reader.scrollTo(id, anchor: .center) }
                selection.lastChannel = id
                focused = id
            }
        }
    }
}

private struct LiveStationRow: View {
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

    private var detailColor: Color { .primary.opacity(contrast == .increased ? 0.9 : 0.68) }

    var body: some View {
        let saved = library.isFavourite(channel)
        let current = channel.current(at: now)
        let next = wide ? channel.next(at: now) : nil
        let label = library.live.original ? nil : library.stations.label(for: channel)
        let versions = library.stations.versions(of: channel)
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Text(heading).font(.subheadline.bold()).foregroundStyle(detailColor)
                    .padding(.vertical, 9).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 6) {
                Button { tune(channel) } label: {
                    HStack(spacing: 12) {
                        if !type.isAccessibilitySize { StationMark(channel: channel) }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(label?.title ?? channel.name).font(.headline).lineLimit(type.isAccessibilitySize ? nil : 2)
                                if let quality = label?.quality {
                                    Text(quality.rawValue).font(.caption2.bold()).fixedSize()
                                        .padding(.horizontal, 4).padding(.vertical, 2)
                                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                                }
                            }
                            if let match, match.start > now {
                                Text(match.start.formatted(date: .abbreviated, time: .shortened) + " · " + match.title)
                                    .font(.subheadline).foregroundStyle(detailColor).lineLimit(2)
                            } else if let current {
                                Text(current.title).font(.subheadline).foregroundStyle(detailColor)
                                    .lineLimit(type.isAccessibilitySize ? nil : 1)
                            }
                            if showGroup {
                                let context = [library.stations.liveGroups.count > 1 ? channel.group : "",
                                    library.ordered.filter { !$0.source.isMediaServer }.count > 1 ?
                                        library.account(for: channel)?.label ?? "" : ""].filter { !$0.isEmpty }
                                if !context.isEmpty {
                                    Text(context.joined(separator: " · ")).font(.caption).foregroundStyle(detailColor).lineLimit(1)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if !type.isAccessibilitySize {
                            if let current, (match?.start ?? now) <= now {
                                VStack(spacing: 4) {
                                    if next?.start != current.end {
                                        Text(current.end, style: .time).font(.caption.monospacedDigit())
                                    }
                                    ProgressView(value: current.fraction(at: now)).tint(.primary)
                                        .frame(width: 48)
                                }.foregroundStyle(detailColor)
                            }
                            if wide, (match?.start ?? now) <= now {
                                VStack(alignment: .leading, spacing: 3) {
                                    if let upcoming = next {
                                        Text(upcoming.start, style: .time).font(.caption.monospacedDigit())
                                        Text(upcoming.title).font(.subheadline).lineLimit(2)
                                    }
                                }.foregroundStyle(detailColor).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    #if os(tvOS)
                        .padding(.horizontal, 22)
                    #endif
                    .padding(.vertical, 7).contentShape(Rectangle())
                }
                .focused(focus, equals: channel.id)
                .accessibilityIdentifier("channel." + channel.name)
                .accessibilityHint("Watch live")
                .accessibilityAddTraits(selected ? .isSelected : [])
                #if os(tvOS)
                    .buttonStyle(.card)
                #else
                    .buttonStyle(.plain)
                #endif
                .contextMenu {
                    Button(action: details) { Label("Programme details", systemImage: "info.circle") }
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
                    Spacer().frame(width: 54)
                #elseif os(macOS)
                    Button(action: details) { Label("Programme details", systemImage: "info.circle").labelStyle(.iconOnly) }
                        .buttonStyle(.plain)
                #endif
                Button { Task { await library.toggle(channel) } } label: {
                    Image(systemName: saved ? "star.fill" : "star")
                        .foregroundStyle(saved ? Color.primary : detailColor)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel((saved ? "Remove from favourites, " : "Add to favourites, ") + channel.name)
                #if !os(tvOS)
                    .buttonStyle(.plain)
                #endif
            }
            #if !os(tvOS)
                Divider().padding(.leading, type.isAccessibilitySize ? 0 : 54)
            #endif
        }
        .padding(.horizontal, 14)
        #if os(tvOS)
            .padding(.vertical, 17)
        #endif
        .background(selected ? Color.primary.opacity(0.06) : Color.clear)
    }
}

private struct LiveInfo: View {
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
                Button("Done") { dismiss() }
            }.navigationTitle("Programme details")
        }
        #if os(macOS)
            .frame(width: 440, height: 440)
        #endif
    }

    private func programme(_ show: Programme, title: LocalizedStringKey) -> some View {
        Section(title) {
            Text(show.title).font(.headline)
            Text((show.start..<show.end).formatted(date: .omitted, time: .shortened))
            if let summary = show.summary { Text(summary) }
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
