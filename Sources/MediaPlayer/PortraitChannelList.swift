#if os(iOS)
    import MediaCore
    import SwiftUI

    extension Playback {
        var canBrowsePortraitChannels: Bool {
            canStep && displayedChannel?.replayTitle == nil && secondChannel == nil && multiviewIssue == nil
        }
    }

    /// Local to a playback session, including rotation and a failed tune.
    struct PortraitChannelFilter: Equatable {
        var group = ""
        var favouritesOnly = false
        var showingSearch = false
        var search = ""
    }

    /// The guide owns the stepping order. Only an explicit row tap tunes a channel.
    struct PortraitChannelList: View {
        @Environment(Playback.self) private var playback
        @Environment(Library.self) private var library
        @Environment(\.locale) private var locale
        @Environment(\.dynamicTypeSize) private var type
        @Binding var filter: PortraitChannelFilter
        @FocusState private var searching: Bool
        @State private var revision: UUID?
        @State private var ordered: [Channel] = []
        @State private var groups: [LiveGroup] = []
        @State private var channels: [Channel] = []

        private struct Request: Equatable {
            let revision: UUID
            let filter: PortraitChannelFilter
            let favourites: Set<String>
        }

        var body: some View {
            let selected = playback.displayedChannel?.id
            let request = Request(revision: library.stations.revision, filter: filter,
                favourites: filter.favouritesOnly ? library.favouriteIDs : [])
            VStack(spacing: 0) {
                filters
                ScrollViewReader { reader in
                    List {
                        if revision != nil && channels.isEmpty {
                            if filter != PortraitChannelFilter() {
                                Button("Clear filters") { filter = PortraitChannelFilter() }
                                    .accessibilityIdentifier("portrait.clear")
                            }
                            Text("No matching channels").foregroundStyle(.secondary)
                        }
                        ForEach(channels) { channel in
                            row(channel, current: channel.id == selected)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.immediately)
                    .task(id: request) {
                        guard let rows = await matches(request), !Task.isCancelled else { return }
                        channels = rows
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        // A row at accessibility sizes can be taller than the viewport.
                        if let id = playback.displayedChannel?.id, rows.contains(where: { $0.id == id }) {
                            reader.scrollTo(id, anchor: type.isAccessibilitySize ? .top : .center)
                        } else if let first = rows.first {
                            reader.scrollTo(first.id, anchor: .top)
                        }
                    }
                    .onChange(of: selected) { _, id in
                        // Leave a tapped row in place. Only scroll as far as a step requires.
                        if let id { reader.scrollTo(id, anchor: type.isAccessibilitySize ? .top : nil) }
                    }
                }
            }
        }

        private func matches(_ request: Request) async -> [Channel]? {
            let index = library.stations
            let criteria = request.filter
            if revision != index.revision {
                // A new query can reuse the guide order and group menu for this snapshot.
                ordered = playback.channelOrder.ordered(in: index)
                let ids = Set(ordered.compactMap { index.groupID(of: $0) })
                groups = index.visibleGroups.filter { ids.contains($0.id) }
                revision = index.revision
                if !criteria.group.isEmpty && !ids.contains(criteria.group) {
                    filter.group = ""
                    return nil
                }
            }
            if !criteria.search.isEmpty {
                do { try await Task.sleep(for: .milliseconds(130)) } catch { return nil }
            }
            var rows = ordered
            if !criteria.group.isEmpty { rows = rows.filter { index.groupID(of: $0) == criteria.group } }
            if criteria.favouritesOnly { rows = rows.filter { request.favourites.contains($0.id) } }
            if criteria.search.isEmpty { return rows }
            return try? await index.findChannels(criteria.search, in: rows)
        }

        private func title(_ group: LiveGroup) -> String {
            let name = library.groupTitle(group, locale: locale)
            if let source = group.source, let account = library.connections[source],
                library.ordered.filter({ !$0.source.isMediaServer }).count > 1 {
                return name + " · " + account.label
            }
            return name
        }

        private var filters: some View {
            HStack(spacing: 4) {
                if filter.showingSearch {
                    TextField("Find a channel", text: $filter.search)
                        .focused($searching).submitLabel(.search)
                        .autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("portrait.searchField")
                    Button("Cancel") {
                        filter.showingSearch = false
                        filter.search = ""
                    }.frame(minHeight: 44)
                } else {
                    Menu {
                        Picker("Group", selection: $filter.group) {
                            Text("All groups").tag("")
                            ForEach(groups) { group in
                                Text(verbatim: title(group)).tag(group.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if let group = groups.first(where: { $0.id == filter.group }) {
                                Text(verbatim: title(group))
                            } else {
                                Text("All groups")
                            }
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        .font(.headline).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("portrait.groups")
                    Button { filter.favouritesOnly.toggle() } label: {
                        Image(systemName: filter.favouritesOnly ? "star.fill" : "star")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Favourites only")
                    .accessibilityAddTraits(filter.favouritesOnly ? .isSelected : [])
                    .accessibilityIdentifier("portrait.favourites")
                    Button {
                        filter.showingSearch = true
                        searching = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Search")
                    .accessibilityIdentifier("portrait.search")
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 16)
        }

        private func row(_ channel: Channel, current: Bool) -> some View {
            Button {
                searching = false
                guard !current, let account = library.account(for: channel) else { return }
                playback.queueChannel(channel, account: account)
            } label: {
                PortraitChannelLabel(channel: channel, selected: current)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(current ? .isSelected : [])
            .accessibilityIdentifier("portrait.channel." + channel.name)
            .listRowBackground(current ? Color.white.opacity(0.14) : Color.clear)
            .contextMenu {
                if let owner = library.account(for: channel), playback.canAddTile(channel, account: owner) {
                    Button("Watch Both Channels") { playback.addTile(channel, account: owner) }
                }
                Button(library.isFavourite(channel) ? "Remove Favourite" : "Add Favourite") {
                    Task { await library.toggle(channel) }
                }
            }
        }
    }

    private struct PortraitChannelLabel: View {
        @Environment(\.dynamicTypeSize) private var type
        let channel: Channel
        let selected: Bool

        var body: some View {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                let current = channel.current(at: tick.date)
                let large = type.isAccessibilitySize
                HStack(alignment: large ? .top : .center, spacing: 12) {
                    if !large { StationMark(channel: channel) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: channel.name).font(.headline).lineLimit(large ? nil : 2)
                        if let current {
                            Text(verbatim: current.title).font(.subheadline)
                                .foregroundStyle(.secondary).lineLimit(large ? nil : 1)
                            if large {
                                Text("Until \(Text(current.end, style: .time))").font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !large, let current {
                        Text(current.end, style: .time).font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).fixedSize()
                    }
                    Image(systemName: "checkmark.circle.fill")
                        .opacity(selected ? 1 : 0).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
        }
    }
#endif
