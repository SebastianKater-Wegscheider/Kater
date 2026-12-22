import MediaCore
import SwiftUI

extension Library {
    func groupTitle(_ group: LiveGroup, locale: Locale, nested: Bool = false) -> String {
        if group.raw.isEmpty { return locale.label("Ungrouped") }
        guard !live.original else { return group.raw }
        if let name = live.organisation.aliases[group.id] { return name }
        guard let path = group.path else { return group.raw }
        return nested ? path.leaf : path.prefix + " · " + path.leaf
    }
}

private extension LiveGroup {
    // A pin and the original row can be visible in the same lazy stack.
    var pinID: String { "pin/" + id }
}

struct LiveGroups: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.locale) private var locale
    var focus: FocusState<String?>.Binding
    let choose: (String) -> Void
    @State private var search = ""
    @State private var expanded = Set<String>()
    @State private var managing = false
    @State private var editing: LiveGroup?
    #if os(tvOS)
        @FocusState private var searchingGroups: Bool
    #endif

    var body: some View {
        let index = library.stations
        let live = library.live
        let groups = index.visibleGroups
        let pinned = live.pinned.compactMap { id in groups.first { $0.id == id } }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? groups : groups.filter {
            $0.matches(query, alias: live.original ? nil : live.organisation.aliases[$0.id])
        }
        let sections = LiveGroup.sections(filtered, folders: query.isEmpty && live.organisation.folders && !live.original)
        VStack(spacing: 0) {
            LiveSearchField(prompt: "Search groups", text: $search, identifier: "live.groupSearch")
                #if os(tvOS)
                    .focused($searchingGroups)
                    .overlay {
                        if search.isEmpty {
                            Label("Search groups", systemImage: "magnifyingglass")
                                .font(.body).foregroundStyle(searchingGroups ? Color.black : Color.white)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(searchingGroups ? Color.white : Color(white: 0.145), in: Capsule())
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                #endif
                .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: rowGap) {
                    if query.isEmpty {
                        shortcut("Favourites", "star", LivePreferences.favourites, library.favourites.count)
                        shortcut("Recent", "clock", LivePreferences.recent, live.recentIDs.filter { index[$0] != nil }.count)
                        shortcut("All channels", "list.bullet", "", library.channels.count)
                        if !pinned.isEmpty {
                            label("Pinned")
                            ForEach(pinned, id: \.pinID) { group in row(group, pinned: true) }
                        }
                        label("Provider groups")
                    }
                    ForEach(sections) { section in
                        if let prefix = section.prefix {
                            let open = expanded.contains(section.id)
                            Button {
                                if open { expanded.remove(section.id) }
                                else { expanded.insert(section.id) }
                            } label: {
                                HStack {
                                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption)
                                    Text(prefix).fontWeight(.semibold)
                                    Spacer()
                                    Text(section.groups.count, format: .number).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                            }
                            .accessibilityValue(open ? "Expanded" : "Collapsed")
                            .accessibilityIdentifier("live.folder." + prefix)
                            .focused(focus, equals: section.id)
                            #if !os(tvOS)
                                .buttonStyle(.plain)
                            #endif
                            if open {
                                ForEach(section.groups) { group in row(group, pinned: false, nested: true).padding(.leading, 14) }
                            }
                        } else if let group = section.groups.first {
                            row(group, pinned: false)
                        }
                    }
                }.padding(.horizontal, 12)
                #if os(tvOS)
                    .padding(.vertical, 14)
                    .buttonStyle(TVRowStyle(inset: 20))
                    .font(.body)
                    .foregroundStyle(.primary)
                #endif
            }
            .overlay {
                if filtered.isEmpty && !query.isEmpty {
                    Text("No matching groups").multilineTextAlignment(.center).padding()
                }
            }
            Divider()
            Button { managing = true } label: {
                Label("Manage groups", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.padding(10).accessibilityIdentifier("live.manage")
        }
        #if !os(tvOS)
            .background(.bar)
        #endif
        .sheet(isPresented: $managing) { LiveManagement() }
        .sheet(item: $editing) { group in NavigationStack { LiveGroupEditor(group: group) } }
        #if KATER_IOS15
        .task(id: library.live.scope) {
            search = ""
            if !live.original, live.organisation.folders,
                let folder = LiveGroup.sections(groups, folders: true).first(where: {
                    $0.prefix != nil && $0.groups.contains(where: { $0.id == live.scope })
                }) { expanded.insert(folder.id) }
        }
        #else
        .onChange(of: library.live.scope, initial: true) { _, key in
            search = ""
            if !live.original, live.organisation.folders,
                let folder = LiveGroup.sections(groups, folders: true).first(where: {
                    $0.prefix != nil && $0.groups.contains(where: { $0.id == key })
                }) {
                expanded.insert(folder.id)
            }
        }
        .onChange(of: focus.wrappedValue) { _, key in
            if key == library.live.scope, let folder = sections.first(where: { section in
                section.groups.contains(where: { $0.id == key })
            }) { expanded.insert(folder.id) }
        }
        #endif
        #if os(tvOS)
            .padding(.horizontal, 15)
        #endif
    }

    private var rowGap: CGFloat {
        #if os(tvOS)
            14
        #else
            5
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
        .accessibilityAddTraits(library.live.scope == key ? .isSelected : [])
        .accessibilityIdentifier("live.shortcut." + key)
        #if !os(tvOS)
            .buttonStyle(.plain)
        #endif
    }

    private func togglePin(_ group: LiveGroup) {
        library.updateLive {
            if $0.pinned.contains(group.id) { $0.pinned.removeAll { $0 == group.id } }
            else { $0.pinned.append(group.id) }
        }
    }

    private func row(_ group: LiveGroup, pinned: Bool, nested: Bool = false) -> some View {
        let active = library.live.scope == group.id
        let isPinned = library.live.pinned.contains(group.id)
        let title = library.groupTitle(group, locale: locale, nested: nested)
        return HStack(spacing: 0) {
            Button { choose(group.id) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).multilineTextAlignment(.leading)
                            #if os(tvOS)
                                .lineLimit(2).minimumScaleFactor(0.85)
                            #endif
                        if let id = group.source, let account = library.connections[id],
                            library.ordered.filter({ !$0.source.isMediaServer }).count > 1 {
                            Text(account.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    #if os(tvOS)
                        Spacer(minLength: 16)
                        Text(group.count, format: .number).font(.caption.monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.80)).fixedSize()
                    #else
                        Spacer(minLength: 4)
                        Text(group.count, format: .number).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    #endif
                    if active { Image(systemName: "checkmark") }
                }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .focused(focus, equals: pinned ? group.pinID : group.id)
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier((pinned ? "live.pinned." : "live.group.") + group.raw)
            #if !os(tvOS)
                .buttonStyle(.plain)
            #endif
            .contextMenu {
                #if os(tvOS)
                    Button(isPinned ? "Unpin group" : "Pin group") { togglePin(group) }
                #endif
                if !library.live.original { Button("Edit group") { editing = group } }
                if isPinned {
                    Button("Move pin to top") {
                        library.updateLive { state in
                            state.pinned.removeAll { $0 == group.id }
                            state.pinned.insert(group.id, at: 0)
                        }
                    }
                }
            }
            #if !os(tvOS)
                Button { togglePin(group) } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel(isPinned ? "Unpin \(title)" : "Pin \(title)")
                    .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                    .buttonStyle(.plain)
            #endif
        }
    }
}

private struct LiveManagement: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private func setting<T>(_ key: WritableKeyPath<LiveOrganisation, T>) -> Binding<T> {
        Binding(get: { library.live.organisation[keyPath: key] }, set: { value in
            library.updateLive { $0.organisation[keyPath: key] = value }
        })
    }

    var body: some View {
        let options = library.live.organisation
        let groups = library.stations.liveGroups
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = groups.filter { query.isEmpty || $0.matches(query, alias: options.aliases[$0.id]) }
        NavigationStack {
            List {
                Section {
                    Toggle("Original playlist", isOn: Binding(get: { library.live.original }, set: { value in
                        library.updateLive { $0.original = value }
                    })).accessibilityIdentifier("live.original")
                } footer: {
                    Text("Show original names, hidden groups, all streams and provider dividers. Custom settings are kept.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section("Organisation") {
                    Toggle("Group by prefix", isOn: setting(\.folders))
                    Toggle("Combine quality variants", isOn: setting(\.combine))
                        .accessibilityIdentifier("live.combine")
                    if options.combine {
                        Picker("Preferred quality", selection: setting(\.preferred)) {
                            Text("Provider order").tag(nil as StreamQuality?)
                            ForEach(StreamQuality.allCases, id: \.self) { tag in Text(tag.rawValue).tag(Optional(tag)) }
                        }
                    }
                    if !options.order.isEmpty {
                        Button("Restore provider order") { library.updateLive { $0.organisation.order = [] } }
                    }
                    if !options.hidden.isEmpty {
                        Button("Show all groups") { library.updateLive { $0.organisation.hidden = [] } }
                    }
                }.disabled(library.live.original)
                Section("Edit groups") {
                    LiveSearchField(prompt: "Search groups", text: $search, identifier: "live.manageSearch")
                    if filtered.isEmpty && !query.isEmpty {
                        Text("No matching groups").foregroundStyle(.secondary)
                        Button("Clear Search") { search = "" }
                    }
                    ForEach(filtered) { group in
                        NavigationLink {
                            LiveGroupEditor(group: group)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(library.groupTitle(group, locale: locale))
                                    if let id = group.source, let account = library.connections[id] {
                                        Text(account.label).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if options.hidden.contains(group.id) { Image(systemName: "eye.slash").accessibilityLabel("Hidden") }
                            }
                        }
                    }
                }.disabled(library.live.original)
            }
            .navigationTitle("Manage groups")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            #if !os(tvOS)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
        }
        #if os(macOS)
            .frame(minWidth: 470, idealWidth: 550, minHeight: 525, idealHeight: 640)
        #endif
    }
}

private struct LiveGroupEditor: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    let group: LiveGroup
    @State private var name = ""
    @State private var hidden = false
    @State private var position = 0

    var body: some View {
        let groups = library.stations.liveGroups
        Form {
            Section("Provider name") {
                Text(group.raw.isEmpty ? locale.label("Ungrouped") : group.raw)
                TextField("Custom name", text: $name)
                    .accessibilityIdentifier("live.rename")
                Toggle("Hide group", isOn: $hidden)
                    .accessibilityIdentifier("live.hide")
            }
            Section("Group order") {
                Text("Position \(position + 1) of \(groups.count)")
                Button("Move to top") { position = 0 }.disabled(position == 0)
                Button("Move up") { position -= 1 }.disabled(position == 0)
                Button("Move down") { position += 1 }.disabled(position + 1 >= groups.count)
                Button("Move to bottom") { position = max(0, groups.count - 1) }
                    .disabled(position + 1 >= groups.count)
            }
            Button("Save") {
                let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
                library.updateLive { state in
                    state.organisation.aliases[group.id] = title.isEmpty ? nil : title
                    if hidden {
                        state.organisation.hidden.insert(group.id)
                        if state.scope == group.id { state.scope = "" }
                    } else { state.organisation.hidden.remove(group.id) }
                    if position != groups.firstIndex(where: { $0.id == group.id }) {
                        state.organisation.move(group.id, to: position, in: groups)
                    }
                }
                dismiss()
            }.disabled(!groups.contains(where: { $0.id == group.id }))
            Button("Cancel") { dismiss() }
        }
        #if !os(tvOS)
            #if !KATER_IOS15
            .formStyle(.grouped)
            #endif
        #endif
        .navigationTitle("Edit group")
        .onAppear {
            name = library.live.organisation.aliases[group.id] ?? ""
            position = groups.firstIndex(where: { $0.id == group.id }) ?? 0
            hidden = library.live.organisation.hidden.contains(group.id)
        }
        #if os(macOS)
            .frame(minWidth: 360, minHeight: 415)
        #endif
    }
}

struct LiveSearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    let identifier: String

    var body: some View {
        #if os(tvOS)
            field
        #else
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                field.textFieldStyle(.plain)
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Label("Clear search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            #if os(iOS)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                            #endif
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            #if os(iOS)
                .frame(minHeight: 44)
            #else
                .frame(minHeight: 32)
            #endif
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        #endif
    }

    private var field: some View {
        TextField(prompt, text: $text)
            .autocorrectionDisabled()
            .accessibilityIdentifier(identifier)
    }
}
