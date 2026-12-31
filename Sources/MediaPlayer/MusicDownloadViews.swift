// SPDX-License-Identifier: MPL-2.0
#if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import MediaCore
import SwiftUI

struct MusicDownloadControl: View {
    let selection: MusicDownload.Selection
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    @State private var authorised = false
    @State private var approving = false
    private var music: MusicPlayback { library.music }
    private var downloads: MusicDownloadController { music.accounts.downloads }
    private var client: OpenSubsonic? { music.accounts.client(for: selection.id.scope.id) }

    var body: some View {
        VStack {
            if let group = downloads.collections.first(where: { $0.id == selection.id }) {
                NavigationLink {
                    DownloadedMusic(scope: selection.id.scope)
                } label: {
                    if group.complete { Label("Downloaded", systemImage: "checkmark.circle.fill") }
                    else { Text("\(group.available.count) of \(group.selection.tracks.count)") }
                }
                .accessibilityIdentifier("music.downloadStatus")
                if !group.complete { MusicDownloadProgress(group: group) }
            } else if downloads.running == selection.id {
                ProgressView().accessibilityLabel("Download progress")
            } else if authorised {
                Button { approving = true } label: { Label("Download", systemImage: "arrow.down.circle") }
                    .accessibilityIdentifier("music.download")
                    .disabled(downloads.running != nil || music.accounts.busy)
                    .alert("Download", isPresented: $approving) {
                        Button("Download") { downloads.begin(selection, music: music) }
                            .accessibilityIdentifier("music.downloadConfirm")
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        let size = selection.bytes.formatted(.byteCount(style: .file).locale(locale))
                        Text("\(selection.name) · \(selection.tracks.count) · \(size)\n\nOnly download your own originals if you have permission to keep personal copies on this device. Removing this source will remove its copies.")
                    }
                MusicDownloadProblem(downloads: downloads, id: selection.id)
            }
        }
        .task(id: client?.readerID) {
            authorised = false
            guard let client, let track = selection.tracks.first,
                  let source = music.accounts.connections.first(where: { $0.scope == selection.id.scope }),
                  source.username != nil else { return }
            do {
                guard try await client.downloadPermission(for: source) else {
                    if !Task.isCancelled, self.client?.readerID == client.readerID {
                        await downloads.remove(selection.id, from: music, revoke: true)
                    }
                    return
                }
                let supported = try await client.supportsDownload(track)
                if !Task.isCancelled, self.client?.readerID == client.readerID { authorised = supported }
            } catch {
                // A failed capability check must not affect streaming.
            }
        }
    }
}

private struct MusicDownloadProblem: View {
    let downloads: MusicDownloadController
    let id: MusicID
    var body: some View {
        if let issue = downloads.issues[id] {
            switch issue {
            case .damaged: Text("Could not verify this recording.")
            case .space: Text("Free up space before resuming the download.")
            case .changed: Text("The recording has changed.")
            case .version: Text("Download unavailable")
            case .permission: Text("The server did not allow this download.")
            }
        } else if downloads.interrupted.contains(id) {
            Text("Download interrupted. Try again.")
        }
    }
}

private struct MusicDownloadProgress: View {
    let group: MusicDownload
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    private var downloads: MusicDownloadController { library.music.accounts.downloads }

    var body: some View {
        let active = downloads.running == group.id
        let received = active ? max(group.received, downloads.progress) : group.received
        let size = group.selection.bytes
        let format = ByteCountFormatStyle(style: .file).locale(locale)
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: received.formatted(format) + " / " + size.formatted(format))
                .foregroundStyle(.secondary).font(.subheadline)
            if !group.complete {
                ProgressView(value: Double(received), total: Double(size)).accessibilityLabel("Download progress")
                if active {
                    Button("Pause") { Task { await downloads.pause(group.id.scope) } }
                        .accessibilityIdentifier("music.downloadPause")
                } else {
                    if downloads.issues[group.id] != nil || downloads.interrupted.contains(group.id) {
                        MusicDownloadProblem(downloads: downloads, id: group.id)
                    } else if group.damaged {
                        Text("Could not verify this recording.")
                    } else {
                        Text("Paused")
                    }
                    Button("Retry") { downloads.begin(group.selection, music: library.music) }
                        .disabled(downloads.running != nil || library.music.accounts.busy)
                        .accessibilityIdentifier("music.downloadRetry")
                }
            }
        }
    }
}

struct DownloadedMusic: View {
    let scope: LibraryScope
    @Environment(Library.self) private var library
    private var downloads: MusicDownloadController { library.music.accounts.downloads }

    var body: some View {
        let groups = downloads.collections.filter { $0.id.scope == scope }
        List {
            ForEach(groups) { group in
                Section {
                    MusicDownloadProgress(group: group)
                    DownloadedTracks(group: group)
                } header: {
                    Text(verbatim: group.selection.name)
                }
            }
        }
        .navigationTitle("Downloaded")
        .overlay {
            if groups.isEmpty { ContentUnavailableView("No downloads", systemImage: "arrow.down.circle") }
        }
    }
}

private struct DownloadedTracks: View {
    let group: MusicDownload
    @Environment(Library.self) private var library
    @State private var removing = false
    @State private var replace: Int?
    private var music: MusicPlayback { library.music }

    private func start(_ index: Int) {
        if music.queue.upcoming.contains(where: \.added) { replace = index }
        else { music.start(group.available, at: index, collection: nil) }
    }

    var body: some View {
        if !group.available.isEmpty {
            Button { start(0) } label: { Label("Play", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("music.localPlay")
                .confirmationDialog("Replace Playing Next?", isPresented: Binding(
                    get: { replace != nil }, set: { if !$0 { replace = nil } }
                ), titleVisibility: .visible, presenting: replace) { index in
                    Button("Replace Queue", role: .destructive) {
                        music.start(group.available, at: index, collection: nil)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("Starting this collection removes the songs you added to Playing Next.")
                }
            ForEach(group.available.indices, id: \.self) { index in
                Button { start(index) } label: {
                    VStack(alignment: .leading) {
                        Text(verbatim: group.available[index].title)
                        if let artist = group.available[index].artist {
                            Text(verbatim: artist).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        Button("Remove Download", role: .destructive) { removing = true }
            .accessibilityIdentifier("music.removeDownload")
            .alert("Remove Download", isPresented: $removing) {
                Button("Remove Download", role: .destructive) {
                    Task { await music.accounts.downloads.remove(group.id, from: music) }
                }
                .accessibilityIdentifier("music.removeDownloadConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the local files only. Songs in other downloads stay on this device.")
            }
    }
}
#endif
