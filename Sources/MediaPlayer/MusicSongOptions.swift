// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import MediaCore
import SwiftUI

struct MusicToolSelection: Identifiable {
    let id = UUID()
    let track: MediaCore.MusicTrack
    var occurrence: MusicOccurrence.ID?
    var displayed: [MusicID] = []
}

extension View {
    @ViewBuilder func songOptions(_ item: Binding<MusicToolSelection?>, accounts: MusicAccounts) -> some View {
        #if os(tvOS)
            fullScreenCover(item: item) { selection in
                MusicSongOptions(selection: selection, accounts: accounts)
                    .background(LinearGradient(colors: [Color(white: 0.095), .black], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea())
                    .preferredColorScheme(.dark)
            }
        #else
            sheet(item: item) { selection in
                MusicSongOptions(selection: selection, accounts: accounts)
                    #if os(macOS)
                        .frame(minWidth: 480, minHeight: 540)
                    #endif
            }
        #endif
    }
}

private struct MusicSongOptions: View {
    let selection: MusicToolSelection
    let accounts: MusicAccounts
    @Environment(\.dismiss) private var dismiss
    @State private var active: MusicEdits?
    @State private var favourite: Bool?
    @State private var name = ""
    @State private var list: MusicListSnapshot?
    @State private var lists: [MusicPlaylist] = []
    @State private var showing = Page.song
    @State private var problem: LocalizedStringKey?
    @State private var busy = true
    @State private var confirm: Move?
    @State private var reload = UUID()

    private enum Page { case song, choose, new }
    private enum Move: Identifiable {
        case previous, next, remove
        var id: Self { self }
        var label: LocalizedStringKey {
            switch self {
            case .previous: "Move Up"
            case .next: "Move Down"
            case .remove: "Remove from Playlist"
            }
        }
    }

    private var song: MusicID { selection.track.id }
    private var source: MusicConnection? { accounts.connections.first { $0.scope == song.scope } }
    private var title: LocalizedStringKey {
        switch showing {
        case .song: "Song Options"
        case .choose: "Add to Playlist"
        case .new: "New Playlist"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let source {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            #if os(tvOS)
                                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                                    .padding(.bottom, 12)
                            #endif
                            Text(verbatim: selection.track.title).font(.headline)
                            if let artist = selection.track.artist { Text(verbatim: artist) }
                            Text(verbatim: source.name).foregroundStyle(.secondary)
                        }
                    }
                    if busy {
                        Section { ProgressView("Checking library…") }
                    } else if let problem {
                        Section {
                            Text(problem)
                            Button("Check Again") { reload = UUID() }
                                .accessibilityIdentifier("music.checkEdit")
                        }
                    } else if let active {
                        switch showing {
                        case .song: commands(active)
                        case .choose: destinations(active)
                        case .new: newList(active)
                        }
                    }
                } else { Text("This music library is no longer connected.") }
            }
            #if os(tvOS)
            .frame(maxWidth: 1050)
            .padding(.top, 44)
            .environment(\.defaultMinListRowHeight, 92)
            #else
            .navigationTitle(title)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if showing == .song {
                        Button("Done") { dismiss() }.accessibilityIdentifier("music.optionsDone")
                    } else {
                        Button("Cancel") { showing = showing == .new ? .choose : .song }
                    }
                }
            }
            .alert("Change Playlist?", isPresented: Binding(
                get: { confirm != nil }, set: { if !$0 { confirm = nil } }
            ), presenting: confirm) { move in
                Button(move.label, role: move == .remove ? .destructive : nil) { apply(move) }
                    .accessibilityIdentifier("music.confirmEdit")
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Only this entry in the selected playlist will change. Other copies and the library file will stay in place.")
            }
        }
        .task(id: reload) { await load() }
        .onChange(of: source) { if source == nil { dismiss() } }
        #if os(tvOS)
        .onExitCommand {
            if showing == .song { dismiss() }
            else { showing = showing == .new ? .choose : .song }
        }
        #endif
    }

    @ViewBuilder private func commands(_ writer: MusicEdits) -> some View {
        Section {
            if let favourite {
                Button {
                    perform {
                        let result = try await writer.favourite(song, value: !favourite)
                        accounts.recordFavourites(result, for: song.scope)
                        self.favourite = !favourite
                    }
                } label: {
                    if favourite { Label("Remove Favourite", systemImage: "star.slash") }
                    else { Label("Favourite", systemImage: "star") }
                }
                .accessibilityIdentifier(favourite ? "music.unstar" : "music.star")
            }
            Button("Add to Playlist", systemImage: "text.badge.plus") {
                perform {
                    guard let client = accounts.client(for: song.scope.id) else { throw MusicLibraryError.missing }
                    lists = try await client.playlists()
                    showing = .choose
                }
            }.accessibilityIdentifier("music.addToList")
        }
        if let entry = selection.occurrence, let list {
            Section {
                if !list.editable {
                    if !list.complete { Text("Read only. Some songs are missing.") }
                    else { Text("This playlist is read only.") }
                } else if list.tracks.map(\.id) != selection.displayed {
                    Text("The playlist has changed. Open it again before editing.")
                } else {
                    if entry.index > 0 {
                        Button("Move Up", systemImage: "arrow.up") { confirm = .previous }
                            .accessibilityIdentifier("music.listUp")
                    }
                    if entry.index + 1 < list.tracks.count {
                        Button("Move Down", systemImage: "arrow.down") { confirm = .next }
                            .accessibilityIdentifier("music.listDown")
                    }
                    Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) { confirm = .remove }
                        .accessibilityIdentifier("music.listRemove")
                }
            } header: { Text(verbatim: list.name) }
        }
    }

    @ViewBuilder private func destinations(_ writer: MusicEdits) -> some View {
        Section {
            Button("New Playlist", systemImage: "plus") { showing = .new }
                .accessibilityIdentifier("music.newList")
            ForEach(lists) { destination in
                Button {
                    perform {
                        let snapshot = try await writer.list(destination.id)
                        guard snapshot.name == destination.name, snapshot.count == destination.reportedCount
                        else { throw MusicEditFailure.changed }
                        _ = try await writer.apply(.append(song), to: snapshot)
                        accounts.playlistsChanged(song.scope)
                        dismiss()
                    }
                } label: { Text(verbatim: destination.name) }
            }
        } header: { Text("Only songs from this library.") }
    }

    @ViewBuilder private func newList(_ writer: MusicEdits) -> some View {
        Section {
            TextField("Playlist name", text: $name)
                .accessibilityIdentifier("music.listName")
            Button("Create") {
                perform {
                    _ = try await writer.create(name, with: song)
                    accounts.playlistsChanged(song.scope)
                    dismiss()
                }
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf8.count > 256)
            .accessibilityIdentifier("music.createList")
        }
    }

    private func apply(_ move: Move) {
        guard let entry = selection.occurrence, let active, let list else { return }
        let edit: MusicEdits.Edit = switch move {
        case .previous: .move(entry, to: entry.index - 1)
        case .next: .move(entry, to: entry.index + 1)
        case .remove: .remove(entry)
        }
        perform {
            let saved = try await active.apply(edit, to: list)
            let destination: Int = switch move {
            case .previous: entry.index - 1
            case .next: entry.index + 1
            case .remove: min(entry.index, saved.tracks.count - 1)
            }
            accounts.playlistsChanged(song.scope, selection: destination >= 0 ? .init(list: list.id, index: destination) : nil)
            dismiss()
        }
    }

    private func load() async {
        guard let writer = accounts.writer(for: song.scope), let client = accounts.client(for: song.scope.id) else {
            busy = false
            problem = "Reconnect this music library."
            return
        }
        busy = true
        favourite = nil
        list = nil
        problem = nil
        showing = .song
        active = writer
        defer { busy = false }
        do {
            guard try await writer.available() else { throw MusicEditFailure.unavailable }
            if let entry = selection.occurrence { list = try await writer.list(entry.playlist) }
            do {
                let songs = try await client.favouriteSongs()
                try Task.checkCancellation()
                accounts.recordFavourites(songs, for: song.scope)
                favourite = songs.contains { $0.id == song }
            } catch MusicLibraryError.forbidden {
                // A server can grant playlist access without access to favourites.
                favourite = nil
            }
        } catch { failure(error) }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy, source != nil else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { try await action() }
            catch { failure(error) }
        }
    }

    private func failure(_ error: Error) {
        switch error {
        case MusicEditFailure.readOnly: problem = "This playlist is read only."
        case MusicEditFailure.unavailable: problem = "This server doesn’t support library edits."
        case MusicEditFailure.changed:
            accounts.playlistsChanged(song.scope)
            problem = "The playlist has changed. Open it again before editing."
        case MusicEditFailure.uncertain:
            accounts.playlistsChanged(song.scope)
            problem = "The server may have saved the change. Check the library before trying again."
        case MusicLibraryError.forbidden: problem = "This account can’t edit this item."
        case MusicLibraryError.reauthenticate: problem = "Reconnect this music library."
        default: problem = "Couldn’t check your library."
        }
    }
}
#endif
