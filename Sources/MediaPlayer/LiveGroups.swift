import MediaCore
import SwiftUI

extension Library {
    func groupTitle(_ group: LiveGroup) -> String {
        group.raw.isEmpty ? String(localized: "Ungrouped") : group.raw
    }
}

struct LiveGroups: View {
    @Environment(Library.self) private var library
    var focus: FocusState<String?>.Binding
    let choose: (String) -> Void
    @State private var search = ""

    var body: some View {
        let index = library.stations
        let live = library.live
        let groups = index.liveGroups
        let pinned = live.pinned.compactMap { id in groups.first { $0.id == id } }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? groups : groups.filter {
            library.groupTitle($0).localizedStandardContains(query)
        }
        VStack(spacing: 0) {
            TextField("Search groups", text: $search)
                .accessibilityIdentifier("live.groupSearch")
                #if !os(tvOS)
                    .textFieldStyle(.roundedBorder)
                #endif
                .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if query.isEmpty {
                        shortcut("Favourites", "star", LivePreferences.favourites, library.favourites.count)
                        shortcut("Recent", "clock", LivePreferences.recent, live.recentIDs.filter { index[$0] != nil }.count)
                        shortcut("All channels", "list.bullet", "", library.channels.count)
                        if !pinned.isEmpty {
                            label("Pinned")
                            ForEach(pinned) { group in row(group, pinned: true) }
                        }
                        label("Provider groups")
                    }
                    ForEach(filtered) { group in row(group, pinned: false) }
                    if filtered.isEmpty && !query.isEmpty { Text("No matching groups").padding() }
                }.padding(.horizontal, 12)
                #if os(tvOS)
                    .padding(.vertical, 30)
                #endif
            }
            Divider()
            Toggle("Original playlist", isOn: Binding(get: { library.live.original }, set: { value in
                library.updateLive { $0.original = value }
            })).padding(12)
                .accessibilityHint("Show provider dividers as channels")
        }
        #if os(tvOS)
            .padding(.horizontal, 15)
        #endif
    }

    private func label(_ name: LocalizedStringKey) -> some View {
        Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.top, 14).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
    }

    private func shortcut(_ name: LocalizedStringKey, _ symbol: String, _ key: String, _ count: Int) -> some View {
        Button { choose(key) } label: {
            HStack {
                Label(name, systemImage: symbol)
                Spacer(minLength: 3)
                Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary)
                if library.live.scope == key { Image(systemName: "checkmark") }
            }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .focused(focus, equals: key)
        .accessibilityIdentifier("live.shortcut." + key)
        #if !os(tvOS)
            .buttonStyle(.plain)
        #endif
    }

    private func row(_ group: LiveGroup, pinned: Bool) -> some View {
        let active = library.live.scope == group.id
        let isPinned = library.live.pinned.contains(group.id)
        let title = library.groupTitle(group)
        return HStack(spacing: 0) {
            Button { choose(group.id) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).multilineTextAlignment(.leading)
                        if let id = group.source, let account = library.connections[id],
                            library.ordered.filter({ !$0.source.isMediaServer }).count > 1 {
                            Text(account.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(group.count, format: .number).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    if active { Image(systemName: "checkmark") }
                }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .focused(focus, equals: pinned ? "pin/" + group.id : group.id)
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier((pinned ? "live.pinned." : "live.group.") + group.raw)
            #if !os(tvOS)
                .buttonStyle(.plain)
            #endif
            Button {
                library.updateLive {
                    if isPinned { $0.pinned.removeAll { $0 == group.id } }
                    else { $0.pinned.append(group.id) }
                }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel((isPinned ? "Unpin " : "Pin ") + title)
            #if !os(tvOS)
                .buttonStyle(.plain)
            #endif
        }
    }
}
