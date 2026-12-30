// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import MediaCore
import SwiftUI

/// A snapshot for a single fictional library. Occurrence IDs stay stable
/// through moves, including adjacent instances of the same recording.
struct PreviewCollection: Codable {
    struct Entry: Identifiable, Codable {
        let id: UUID
        let title: String
        let subtitle: String
        init(_ title: String, _ subtitle: String) {
            self.id = UUID()
            self.title = title
            self.subtitle = subtitle
        }
    }

    struct Playlist: Identifiable, Codable {
        let id: UUID
        let name: String
        var entries: [Entry]
    }

    enum Storage: String, Codable { case saving, interrupted, saved }
    var favourites: Set<MediaRequest.Subject> = []
    var lists: [Playlist] = [.init(id: UUID(), name: "After Hours", entries: [
        Entry("Red Ferry", "Mara Vale · Studio"), Entry("Red Ferry", "Mara Vale · Live")
    ])]
    var offline: [MediaRequest.Subject: Storage] = [:]
}

struct PreviewCollectionView: View {
    let model: RequestPreview
    let item: PreviewTitle
    @State private var adding = false
    @State private var name = ""
    @State private var removingCopy = false

    private func append(_ index: Int) {
        model.collection.lists[index].entries.append(.init(item.title, item.subtitle))
    }

    var body: some View {
        List {
            Section {
                Text(verbatim: item.title).font(.headline)
                Text(verbatim: item.subtitle)
                Text("Simulation only. Nothing is sent.").foregroundStyle(.secondary)
                if model.collection.favourites.contains(item.id) {
                    Button("Remove Favourite", systemImage: "star.slash") { model.collection.favourites.remove(item.id) }
                } else {
                    Button("Favourite", systemImage: "star") { model.collection.favourites.insert(item.id) }
                }
            }
            Section("Add to Playlist") {
                ForEach(model.collection.lists) { list in
                    Button {
                        guard let index = model.collection.lists.firstIndex(where: { $0.id == list.id }) else { return }
                        append(index)
                    } label: {
                        Label(list.name, systemImage: "plus.circle")
                    }
                }
                Button("New Playlist", systemImage: "plus") { name = ""; adding = true }
                    .alert("New Playlist", isPresented: $adding) {
                        TextField("Name", text: $name)
                        Button("Create") {
                            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            model.collection.lists.append(.init(id: UUID(), name: trimmed,
                                                                entries: [.init(item.title, item.subtitle)]))
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Cancel", role: .cancel) {}
                    }
            }
            Section("Playlists") {
                ForEach(model.collection.lists) { list in
                    NavigationLink {
                        PreviewPlaylist(model: model, id: list.id)
                    } label: {
                        HStack {
                            Text(verbatim: list.name)
                            Spacer()
                            Text(verbatim: String(list.entries.count)).foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink {
                    List {
                        Text("Read only. A song is missing.").foregroundStyle(.secondary)
                        Text(verbatim: "Red Ferry")
                        Text("Unavailable").foregroundStyle(.secondary)
                        Text(verbatim: "Red Ferry")
                    }.navigationTitle("Imported").musicInset()
                } label: { Label("Imported", systemImage: "lock") }
            }
            #if !os(tvOS)
                Section("Offline Preview") {
                    Text("Storage simulation. No file is saved.").foregroundStyle(.secondary)
                    switch model.collection.offline[item.id] {
                    case nil:
                        Button("Simulate Save") { model.collection.offline[item.id] = .saving }
                    case .saving:
                        ProgressView(value: 0.5)
                        Button("Continue") { model.collection.offline[item.id] = .saved }
                        Button("Interrupt") { model.collection.offline[item.id] = .interrupted }
                        Button("Cancel", role: .cancel) { model.collection.offline[item.id] = nil }
                    case .interrupted:
                        Text("Interrupted")
                        Button("Retry") { model.collection.offline[item.id] = .saving }
                    case .saved:
                        Label("Saved in simulation", systemImage: "checkmark.circle")
                        Button("Remove Copy", role: .destructive) { removingCopy = true }
                            .alert("Remove local copy?", isPresented: $removingCopy) {
                                Button("Remove", role: .destructive) { model.collection.offline[item.id] = nil }
                                Button("Cancel", role: .cancel) {}
                            }
                    }
                }
            #endif
        }.navigationTitle("Collection Preview").musicInset()
    }
}

private struct PreviewPlaylist: View {
    let model: RequestPreview
    let id: UUID
    @State private var removing: UUID?

    private func change(_ entry: UUID, delta: Int) {
        guard let list = model.collection.lists.firstIndex(where: { $0.id == id }),
              let index = model.collection.lists[list].entries.firstIndex(where: { $0.id == entry }) else { return }
        if delta == 0 {
            model.collection.lists[list].entries.remove(at: index)
        } else if model.collection.lists[list].entries.indices.contains(index + delta) {
            model.collection.lists[list].entries.swapAt(index, index + delta)
        }
    }

    var body: some View {
        if let list = model.collection.lists.first(where: { $0.id == id }) {
            List {
                ForEach(list.entries) { entry in
                    Menu {
                        if entry.id != list.entries.first?.id {
                            Button("Move Up", systemImage: "arrow.up") { change(entry.id, delta: -1) }
                        }
                        if entry.id != list.entries.last?.id {
                            Button("Move Down", systemImage: "arrow.down") { change(entry.id, delta: 1) }
                        }
                        Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) { removing = entry.id }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: entry.title)
                                Text(verbatim: entry.subtitle).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                if list.entries.isEmpty { Text("No songs available") }
            }
            .navigationTitle(list.name)
            .alert("Remove entry?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                   presenting: removing) { entry in
                Button("Remove", role: .destructive) { change(entry, delta: 0) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Only this occurrence will be removed.")
            }
            .musicInset()
        }
    }
}
#endif
