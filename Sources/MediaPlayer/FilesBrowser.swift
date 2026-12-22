import ImageIO
import MediaCore
import SwiftUI
import UniformTypeIdentifiers

#if !KATER_IOS15
private struct FileSearch: ViewModifier {
    let available: Bool
    @Binding var query: String

    func body(content: Content) -> some View {
        if available {
            content.searchable(text: $query, prompt: "Search files")
        } else {
            content
        }
    }
}

struct FilesBrowser: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var reconnecting: FileLibrary?
    @State private var removing: FileLibrary?
    @State private var message: String?
    @State private var work: Task<Void, Never>?
    @State private var folders = [UUID: String]()
    @State private var onlyFavourites = false
    @State private var search = ""
    @State private var editing: FileIndex.Video?
    @State private var editedLibrary: FileLibrary?
    @State private var title = ""
    private struct Identification: Identifiable {
        let id: UUID
        let video: FileIndex.Video
    }
    @State private var identification: Identification?
    @State private var hasToken = false
    @State private var forgetToken = false
    @State private var clearingMatches = false
    @Environment(\.openURL) private var openURL
    private struct Handoff {
        let location: FileLibrary
        let video: FileIndex.Video
        let link: MediaLink
        let captions: String?
        let reset: Bool
    }
    @State private var pending: Handoff?
    let dropped: URL?

    @State private var newShare: ShareKind?
    @State private var showDAV = false
    @State private var davAddress = ""
    @State private var davUsername = ""
    @State private var davPassword = ""

    private var allowed: [UTType] {
        [.folder, .movie, .video] + ["mkv", "webm", "m2ts", "ts", "avi", "strm", "strmlnk"].compactMap { UTType(filenameExtension: $0) }
    }

    var body: some View {
        NavigationStack {
            List {
                if work != nil {
                    Section {
                        ProgressView("Opening media…")
                        Button("Cancel") { work?.cancel() }
                    }
                }
                if let message {
                    Label(LocalizedStringKey(message), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !library.fileLibraries.isEmpty { Toggle("Favourites only", isOn: $onlyFavourites) }
                if library.fileLibraries.isEmpty { addLocation }
                #if !os(tvOS)
                if !library.offlineCopies.isEmpty {
                    Section("Downloads") {
                        ForEach(library.offlineCopies) { copy in
                            DownloadRow(copy: copy) { dismiss() }
                        }
                    }
                }
                #endif
                ForEach(library.fileLibraries) { location in
                    Section(location.name) {
                        controls(location)
                        let folder = search.isEmpty && !onlyFavourites ? folders[location.id] : nil
                        let children = folder.map { location.index.subfolders(of: $0) } ?? []
                        if let folder {
                            Button {
                                folders[location.id] = folder.isEmpty ? nil : (folder as NSString).deletingLastPathComponent
                            } label: {
                                Label(folder.isEmpty ? "All Videos" : "Up from \(folder)", systemImage: "arrow.up")
                            }
                            ForEach(children, id: \.self) { child in
                                Button {
                                    folders[location.id] = folder.isEmpty ? child : folder + "/" + child
                                } label: { Label(child, systemImage: "folder") }
                            }
                        }
                        let items = location.index.results(search: search, favourites: onlyFavourites, folder: folder)
                        if items.isEmpty && children.isEmpty { Text("No matching videos").foregroundStyle(.secondary) }
                        ForEach(items) { video in row(location, video) }
                    }.disabled(work != nil)
                }
                if !library.fileLibraries.isEmpty { addLocation }
                if hasToken || library.hasTMDBMatches {
                    Section("TMDB") {
                        if library.hasTMDBMatches {
                            Button("Clear All TMDB Matches", role: .destructive) { clearingMatches = true }
                                .disabled(work != nil)
                                .confirmationDialog("Clear all saved TMDB matches for this profile?",
                                    isPresented: $clearingMatches, titleVisibility: .visible) {
                                    Button("Clear All TMDB Matches", role: .destructive) {
                                        library.removeTMDBMatches(all: true)
                                    }
                                    Button("Cancel", role: .cancel) {}
                                } message: {
                                    Text("Pending Trakt transfers using these matches will also be removed. Your files, edits, favourites and progress will stay. This cannot remove activity already sent to Trakt.")
                                }
                        }
                        if hasToken {
                            Button("Forget TMDB Token", role: .destructive) { forgetToken = true }
                                .confirmationDialog("Forget the TMDB token for this profile?", isPresented: $forgetToken,
                                                    titleVisibility: .visible) {
                                    Button("Forget TMDB Token", role: .destructive) {
                                        Task {
                                            do { try await library.rememberTMDB(nil); hasToken = false }
                                            catch { message = PlaybackIssue.keychain.localizedDescription }
                                        }
                                    }
                                    Button("Cancel", role: .cancel) {}
                                }
                        }
                    }
                }
            }
            #if os(macOS)
                .buttonStyle(.borderless)
            #endif
            .modifier(FileSearch(available: !library.fileLibraries.isEmpty, query: $search))
            .onChange(of: library.fileLibraries.isEmpty) { _, empty in
                if empty { search = ""; onlyFavourites = false }
            }
            .navigationTitle("Files")
            .task { hasToken = (try? await library.tmdbToken()) != nil }
            .sheet(item: $identification, onDismiss: {
                Task { hasToken = (try? await library.tmdbToken()) != nil }
            }) { input in
                IdentifyFile(locationID: input.id, video: input.video)
            }
            .sheet(item: $newShare) { kind in
                NetworkFolderForm(kind: kind, previous: reconnecting) { share in
                    connectShare(share, previous: reconnecting)
                }
            }
            .sheet(isPresented: $showDAV, onDismiss: { davPassword = "" }) {
                NavigationStack {
                    Form {
                        Section {
                            ConnectionField("Folder URL", text: $davAddress, prompt: "HTTPS folder URL")
                                .disabled(reconnecting != nil)
                            ConnectionField("Username", text: $davUsername)
                                .disabled(reconnecting != nil)
                            SecureField("App password", text: $davPassword)
                        } footer: {
                            Text("Enter the full WebDAV folder URL. Kater scans this folder and its subfolders with read-only requests. The credentials are saved with the encrypted index on this device. Removing the location clears both.")
                        }
                        .autocorrectionDisabled()
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                        #endif
                    }
                    #if !os(tvOS)
                    .formStyle(.grouped)
                    #endif
                    .navigationTitle("WebDAV")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showDAV = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Connect") { connectDAV() }
                                .disabled(davAddress.isEmpty || davUsername.isEmpty || davPassword.isEmpty)
                        }
                    }
                }
                #if os(macOS)
                    .frame(minWidth: 430, minHeight: 340)
                #endif
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
            .frame(minWidth: 520, minHeight: 510)
        #endif
        #if !os(tvOS)
        .fileImporter(isPresented: $importing, allowedContentTypes: allowed) { result in
            if case .success(let url) = result { scan(url, replacing: reconnecting) }
            else { message = "Access was not granted. Select the location again." }
        }
        .onAppear { if let dropped { scan(dropped, replacing: nil) } }
        #endif
        .confirmationDialog("Open this destination?", isPresented: Binding(get: { pending != nil },
            set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { item in
                if item.link.kind == .strmlnk {
                    Button("Open in Another App") {
                        openURL(item.link.url) { accepted in
                            if !accepted { message = "No app could open this link." }
                        }
                    }
                } else {
                    Button("Play Stream") {
                        start(item.location, item.video, subtitles: item.captions, reset: item.reset, confirmed: item.link)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text(item.link.destination)
                if item.link.kind == .strmlnk { Text("External progress is not reported.") }
            }
        .onDisappear { work?.cancel() }
        .confirmationDialog("Remove this location and its local history?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { location in
            Button("Remove Location", role: .destructive) { library.removeFiles(location.id) }
        }
        .alert("Edit title", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
               presenting: editing) { video in
            TextField("Title", text: $title)
            Button("Save") {
                guard var location = editedLibrary else { return }
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                location.index.choices[video.id, default: .init()].correctedTitle = name.isEmpty ? nil : name
                library.store(location)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private var addLocation: some View {
        #if !os(tvOS)
            Section("On This Device") {
                Button {
                    reconnecting = nil
                    importing = true
                } label: { Label("Open File or Folder", systemImage: "folder.badge.plus") }
                .disabled(work != nil).accessibilityIdentifier("files.open")
            }
        #endif
        Section {
            if SMBShare.available {
                Button { reconnecting = nil; newShare = .smb } label: {
                    Label("Connect SMB", systemImage: "server.rack")
                }.disabled(work != nil).accessibilityIdentifier("files.smb")
            }
            Button { reconnecting = nil; newShare = .nfs } label: {
                Label("Connect NFS", systemImage: "externaldrive.connected.to.line.below")
            }.disabled(work != nil).accessibilityIdentifier("files.nfs")
            Button {
                reconnecting = nil
                davAddress = ""
                davUsername = ""
                davPassword = ""
                showDAV = true
            } label: { Label("Connect WebDAV", systemImage: "network") }
                .disabled(work != nil).accessibilityIdentifier("files.webdav")
        } header: {
            Text("Network")
        } footer: {
            Text("Selected locations and viewing positions are saved on this device. Removing a location leaves the original files untouched.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func controls(_ location: FileLibrary) -> some View {
        Menu("Manage Location") {
            Button(folders[location.id] == nil ? "Browse Folders" : "All Videos") {
                search = ""
                onlyFavourites = false
                folders[location.id] = folders[location.id] == nil ? "" : nil
            }
            Button("Rescan") { scan(nil, replacing: location) }
            if location.index.lookupFolders?.isEmpty == false {
                Button("Disable TMDB for All Folders") {
                    var updated = location
                    for folder in location.index.lookupFolders ?? [] { updated.index.permitLookup(false, folder: folder) }
                    library.store(updated)
                }
            }
            Button("Reconnect…") {
                reconnecting = location
                if let share = location.share {
                    switch share {
                    case .smb: newShare = .smb
                    case .nfs: newShare = .nfs
                    }
                } else if let source = location.webDAV {
                    davAddress = source.root.absoluteString
                    davUsername = source.username
                    davPassword = ""
                    showDAV = true
                } else { importing = true }
            }
            Button("Remove Location", role: .destructive) { removing = location }
        }
    }

    private func row(_ location: FileLibrary, _ video: FileIndex.Video) -> some View {
        let local = location.index.choices[video.id] ?? .init()
        return HStack {
            Button { start(location, video) } label: {
                HStack {
                    FilePoster(location: location, video: video)
                    VStack(alignment: .leading, spacing: 4) {
                        if let series = video.displaySeries(local) {
                            Text("\(series) · S\(video.season ?? 1) E\(video.episode ?? 0)").font(.caption)
                        }
                        Text(video.displayTitle(local)).font(.headline)
                        if let summary = video.overview ?? local.match?.overview { Text(summary).font(.caption).lineLimit(2) }
                        let scores = video.scores(local)
                        if !scores.isEmpty {
                            Text(verbatim: scores.map(\.label).joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary)
                        }
                        if local.seconds > 0 { Text("Resume at \(local.seconds.timestamp)").font(.subheadline) }
                    }
                    Spacer()
                    if local.favourite { Image(systemName: "star.fill").foregroundStyle(.orange) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button(local.favourite ? "Remove Favourite" : "Add Favourite") {
                    var updated = location
                    updated.index.choices[video.id, default: .init()].favourite.toggle()
                    library.store(updated)
                }
                Button("Edit Title") { title = local.correctedTitle ?? video.title; editedLibrary = location; editing = video }
                if video.link == nil && video.identifiers.isEmpty {
                    Button(local.match == nil ? "Identify with TMDB…" : "Review TMDB Match…") {
                        identification = Identification(id: location.id, video: video)
                    }
                }
                if local.seconds > 0 { Button("Start Over") { start(location, video, reset: true) } }
                ForEach(video.subtitles.filter { ["srt", "vtt"].contains(($0 as NSString).pathExtension.lowercased()) },
                    id: \.self) { path in
                    Button("Play with \((path as NSString).lastPathComponent)") { start(location, video, subtitles: path) }
                }
            } label: { Label("File Options", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
        }
    }

    private func start(_ location: FileLibrary, _ video: FileIndex.Video, subtitles: String? = nil, reset: Bool = false, confirmed: MediaLink? = nil) {
        guard work == nil else { return }
        message = nil
        work = Task {
            defer { work = nil }
            do {
                if video.link != nil && confirmed == nil {
                    let link = try await location.destination(for: video)
                    try Task.checkCancellation()
                    pending = Handoff(location: location, video: video, link: link, captions: subtitles, reset: reset)
                    return
                }
                let file = try await location.open(video, subtitles: subtitles, confirmed: confirmed)
                try Task.checkCancellation()
                dismiss()
                playback.play(.file(file), at: reset ? 0 : nil)
            } catch {
                if !Task.isCancelled {
                    message = video.link == nil ? "File unavailable. Reconnect the drive or select the location again."
                        : "Invalid, changed or unsupported link. Choose a single HTTP or HTTPS destination."
                }
            }
        }
    }

    private func publish(_ scanned: FileLibrary, replacing old: FileLibrary?) {
        var updated = scanned
        if let old {
            guard let current = library.fileLibraries.first(where: { $0.id == old.id }) else { return }
            updated.index.mergeEdits(since: old.index, current: current.index)
        }
        folders[updated.id] = nil
        library.store(updated)
    }

    private func connectShare(_ share: NetworkShare, previous: FileLibrary?) {
        guard work == nil else { return }
        message = nil
        work = Task {
            defer { work = nil }
            do {
                let updated = try await FileLibrary(share: share, reconnecting: previous)
                try Task.checkCancellation()
                publish(updated, replacing: previous)
            } catch {
                if !Task.isCancelled {
                    switch error as? PlaybackIssue {
                    case .rejected: message = "Access denied. Check the account and read permissions."
                    case .missing: message = "The share or folder is missing. Check its name and path."
                    case .unsupported: message = "This server or protocol is unavailable in this build."
                    default: message = "Couldn’t read this share. Check the server and local network access. The previous index is unchanged."
                    }
                }
            }
        }
    }

    private func connectDAV() {
        let address = davAddress
        let user = davUsername
        let password = davPassword
        let old = reconnecting
        message = nil
        showDAV = false
        work = Task {
            defer { work = nil }
            do {
                let folder = try WebDAV(address: address, username: user, password: password)
                let updated = try await FileLibrary(webDAV: folder, reconnecting: old)
                try Task.checkCancellation()
                publish(updated, replacing: old)
            } catch {
                if !Task.isCancelled {
                    message = "Couldn’t open the WebDAV folder. Check the HTTPS folder URL, app password and read permission."
                }
            }
        }
    }

    private func scan(_ url: URL?, replacing old: FileLibrary?) {
        guard work == nil else { return }
        message = nil
        work = Task {
            defer { work = nil }
            do {
                let next: FileLibrary
                if let old { next = try await old.rescanning(reconnecting: url) }
                else {
                    #if os(tvOS)
                    return
                    #else
                    guard let url else { return }
                    next = try await FileLibrary(opening: url)
                    #endif
                }
                try Task.checkCancellation()
                publish(next, replacing: old)
                if old == nil, let video = next.index.videos.first, video.path.isEmpty {
                    if video.link != nil {
                        pending = try await Handoff(location: next, video: video, link: next.destination(for: video), captions: nil, reset: false)
                        return
                    }
                    let file = try await next.open(video)
                    try Task.checkCancellation()
                    dismiss()
                    playback.play(.file(file))
                }
            } catch {
                if !Task.isCancelled {
                    message = "Couldn’t read this location. Check access, download cloud files or reconnect the drive. The previous index is unchanged."
                }
            }
        }
    }
}

#if !os(tvOS)
struct DownloadsView: View {
    @State private var selectedBook: String?
    @Environment(Library.self) private var library

    var body: some View {
        let copies = library.offlineCopies
        let audio = library.listening
        let books = audio.enabled && audio.catalogueIssue != .rejected
            ? audio.downloads.values.sorted { $0.book.title.localizedStandardCompare($1.book.title) == .orderedAscending } : []
        let accessible = Set(audio.books.map(\.id))
        let readyBooks = books.filter { $0.finished && accessible.contains($0.book.id) }
        let pendingBooks = books.filter { !$0.finished && accessible.contains($0.book.id) }
        let missingBooks = books.filter { !accessible.contains($0.book.id) }
        let transfers = copies.filter { $0.digest == nil }
        let ready = library.readyVideos
        let unavailable = copies.filter { $0.digest != nil && !library.isAvailable($0) }
        List {
            if !ready.isEmpty || !readyBooks.isEmpty {
                Section("Available Offline") {
                    recordings(readyBooks)
                    ForEach(ready) { DownloadRow(copy: $0, grouped: true) }
                }
            }
            if !transfers.isEmpty || !pendingBooks.isEmpty {
                Section("Transfers") {
                    recordings(pendingBooks)
                    ForEach(transfers) { DownloadRow(copy: $0) }
                }
            }
            if !unavailable.isEmpty || !missingBooks.isEmpty {
                Section("Unavailable downloads") {
                    recordings(missingBooks)
                    ForEach(unavailable) { DownloadRow(copy: $0) }
                }
            }
        }
        .overlay {
            if copies.isEmpty && books.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle",
                    description: Text("When a source is available, open a film, episode or audiobook and choose Download."))
            }
        }
        .navigationTitle("Downloads")
        .navigationDestination(item: $selectedBook) { id in
            if let book = audio.books.first(where: { $0.id == id }) {
                BookDetail(audio: audio, book: book)
            } else {
                ContentUnavailableView("Title unavailable", systemImage: "headphones")
            }
        }
        .task { await library.checkDownloads() }
    }

    private func recordings(_ copies: [BookDownload]) -> some View {
        let audio = library.listening
        return ForEach(copies) { copy in
            let book = audio.books.first { $0.id == copy.book.id } ?? copy.book
            BookDownloadControls(audio: audio, book: book, showBook: { selectedBook = book.id })
                .padding(.vertical, 6)
        }
    }
}

private struct DownloadRow: View {
    @Environment(Library.self) private var library
    let copy: OfflineCopy
    var grouped = false
    var started: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !grouped {
                Text(verbatim: copy.film.name).font(.headline)
                Text([copy.film.subtitle, library.account(for: copy.film)?.label ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            DownloadControls(film: copy.film, grouped: grouped, listRow: grouped, started: started)
        }.padding(.vertical, 6)
    }
}

extension View {
    func confirmOriginalDownload(_ film: Film, showing: Binding<Bool>, action: @escaping () -> Void) -> some View {
        confirmationDialog(Text(verbatim: film.isEpisode ? film.subtitle : film.name),
                           isPresented: showing, titleVisibility: .visible) {
            Button("Download Original", action: action)
            Button("Cancel", role: .cancel) {}
        } message: {
            #if os(iOS)
                Text("You can switch apps while downloading. Only embedded audio and subtitles are included.")
            #else
                Text("Keep Kater open while downloading. Only embedded audio and subtitles are included.")
            #endif
        }
    }
}

private struct TransferButtonStyle: ViewModifier {
    let compact: Bool
    func body(content: Content) -> some View {
        if compact { content.buttonStyle(.borderless) }
        else { content.buttonStyle(.bordered) }
    }
}

struct DownloadControls: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var type
    @State private var removing = false
    @State private var confirming = false
    @State private var opening = false
    @State private var pausedBytes: Int64?
    @State private var message: String?
    let film: Film
    var grouped = false
    var listRow = false
    var started: () -> Void = {}

    private func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
    }

    private func open(_ saved: OfflineCopy) {
        message = nil
        opening = true
        Task {
            defer { opening = false }
            do {
                let file = try await library.openDownload(saved)
                started()
                playback.play(.file(file))
            } catch { message = error.localizedDescription }
        }
    }

    private func title(_ copy: OfflineCopy) -> some View {
        let details = [film.subtitle, library.account(for: film)?.label ?? "", size(copy.bytes)]
        return Button { open(copy) } label: {
            HStack(spacing: 12) {
                if !type.isAccessibilitySize {
                    Artwork(film: film, still: film.isEpisode)
                        .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: film.name).font(.headline)
                    Text(verbatim: details.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(opening)
    }

    var body: some View {
        let saved = library.shelf(for: film)?.downloads?[film.itemID]
        let received = library.received[film.id]
        let paused = received == nil && saved?.digest == nil ? saved : nil
        let progress = received ?? (paused == nil ? nil : pausedBytes)
        VStack(alignment: .leading, spacing: 8) {
            if let saved {
                let ready = library.isAvailable(saved)
                let unavailable = !ready && saved.digest != nil
                let stackActions = type >= .xxLarge || (ready && !grouped)
                let layout = stackActions
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    if listRow && ready {
                        title(saved)
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            if ready {
                                if !grouped { Label("Available Offline", systemImage: "checkmark.circle.fill") }
                            } else if unavailable {
                                Label("Unavailable on this device", systemImage: "exclamationmark.triangle")
                            } else if let received {
                                Text(received >= saved.bytes ? "Verifying…" : "Downloading")
                            } else {
                                Text("Paused")
                            }
                            Group {
                                if !ready, let progress {
                                    Text("\(size(progress)) of \(size(saved.bytes))")
                                } else {
                                    Text(size(saved.bytes))
                                }
                            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }.font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                    }
                    HStack(spacing: listRow ? 0 : 6) {
                        if ready {
                            Button { open(saved) } label: {
                                if listRow {
                                    Image(systemName: "play.fill").font(.title3)
                                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                } else {
                                    Text(grouped || type.isAccessibilitySize ? "Play" : "Play Offline")
                                }
                            }
                            .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
                            .accessibilityLabel("Play Offline")
                            .disabled(opening).accessibilityIdentifier("download.play")
                        } else if unavailable {
                            Button("Check Again") { Task { await library.checkDownloads() } }
                        } else if received != nil {
                            Button("Pause") { library.pauseDownload(film) }
                                .accessibilityIdentifier("download.pause")
                        } else {
                            Button("Resume") { begin() }.accessibilityIdentifier("download.resume")
                        }
                        Menu {
                            Button(role: .destructive) { removing = true } label: {
                                Label(saved.digest != nil ? "Delete Download" : "Cancel Download", systemImage: "trash")
                            }
                        } label: {
                            Label("Download Options", systemImage: listRow ? "ellipsis" : "ellipsis.circle")
                                .labelStyle(.iconOnly).font(listRow ? .headline : .title3).frame(minWidth: 44, minHeight: 44)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .disabled(playback.choice != nil || opening)
                        .confirmationDialog("Remove this download from the device?", isPresented: $removing, titleVisibility: .visible) {
                            Button("Remove Download", role: .destructive) {
                                Task {
                                    do { try await library.removeDownload(saved); message = nil }
                                    catch { message = error.localizedDescription }
                                }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("“\(film.name)” will be removed from this device. The original stays on the server.")
                            Text("Pending playback positions stay on this device until synced.")
                        }
                    }
                    .modifier(TransferButtonStyle(compact: listRow))
                    .fixedSize(horizontal: !stackActions, vertical: true)
                    .layoutPriority(1)
                }
                if unavailable {
                    Text("Check the source or remove this copy and download it again.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let progress, !ready {
                    ProgressView(value: Double(progress), total: Double(saved.bytes))
                        .progressViewStyle(.linear)
                        .tint(received == nil ? Color.secondary : Color.accentColor)
                        .accessibilityLabel("Download progress")
                }
            } else if received != nil {
                HStack {
                    ProgressView("Preparing download…")
                    Button("Cancel") { library.pauseDownload(film) }.buttonStyle(.bordered)
                }
            } else {
                Button { confirming = true } label: {
                    Label("Download Original", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .accessibilityIdentifier("download.original")
                .confirmOriginalDownload(film, showing: $confirming, action: begin)
            }
            if let problem = message ?? library.downloadErrors[film.id] {
                Label(LocalizedStringKey(problem), systemImage: "exclamationmark.triangle")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: paused?.id) {
            pausedBytes = nil
            guard let paused else { return }
            let count = await library.pausedByteCount(paused)
            if !Task.isCancelled { pausedBytes = count }
        }
    }

    private func begin() {
        message = nil
        library.download(film)
    }
}

#endif

#endif
struct IdentifyFile: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.dismiss) private var dismiss
    let locationID: UUID
    let video: FileIndex.Video
    @State private var token = ""
    @State private var remember = false
    @State private var query = ""
    @State private var language = "en-US"
    @State private var kind: TMDB.Kind = .movie
    @State private var results = [TMDB.Match]()
    @State private var selected: TMDB.Match?
    @State private var work: Task<Void, Never>?
    @State private var message: String?
    private var location: FileLibrary? { library.fileLibraries.first { $0.id == locationID } }
    private var allowed: Bool { location?.index.allowsIdentification(video) == true }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image("TMDB").resizable().scaledToFit().frame(width: 110).accessibilityLabel("TMDB")
                    Text(verbatim: "This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.")
                        .font(.footnote)
                    Text(verbatim: video.title).font(.headline)
                    if let match = location?.index.choices[video.id]?.match {
                        Text(verbatim: match.title + " · " + match.language + " · TMDB #" + String(match.id))
                        Button("Remove Match", role: .destructive) { save(nil) }.disabled(work != nil)
                    }
                    Toggle("Allow searches for this folder", isOn: Binding(get: { allowed }, set: { enabled in
                        guard var latest = location else { return }
                        latest.index.permitLookup(enabled, folder: video.folder)
                        library.store(latest)
                        if !enabled { work?.cancel(); results = []; message = nil }
                    }))
                    Text(verbatim: video.folder.isEmpty ? location?.name ?? "" : video.folder)
                        .font(.footnote).privacySensitive()
                } footer: {
                    Text("Search sends this title, category and language to TMDB. Subfolders need separate permission. Matches work offline for up to 180 days. Local descriptions and title edits take priority.")
                }
                if allowed {
                    Section("Search TMDB") {
                        SecureField("TMDB API Read Access Token", text: $token)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                        Toggle("Remember token in Keychain for this profile", isOn: $remember)
                        TextField("Search title", text: $query)
                        Picker("Category", selection: $kind) {
                            Text("Movie").tag(TMDB.Kind.movie)
                            Text("TV Series").tag(TMDB.Kind.tv)
                        }
                        TextField("Language (for example en-US)", text: $language).autocorrectionDisabled()
                        Button("Search") { search() }.disabled(query.isEmpty || token.isEmpty)
                    }.disabled(work != nil)
                    if work != nil {
                        ProgressView("Searching…")
                        Button("Cancel Search") { work?.cancel() }
                    }
                    if let message { Text(LocalizedStringKey(message)).foregroundStyle(.secondary) }
                    if !results.isEmpty {
                        Section("Choose a match") {
                            ForEach(results) { result in
                                Button { selected = result } label: {
                                    VStack(alignment: .leading) {
                                        Text(verbatim: result.title + (result.year.map { " (\($0))" } ?? "")).font(.headline)
                                        if let summary = result.overview { Text(summary).lineLimit(3).font(.caption) }
                                        if let rating = result.rating { Text(verbatim: rating.label).font(.caption) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            #if !KATER_IOS15
            .formStyle(.grouped)
            #endif
            .navigationTitle("Identify File")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
        .task {
            query = video.series ?? video.title
            kind = video.series == nil && video.episode == nil ? .movie : .tv
            language = library.presentation.language ?? "en-US"
            if let saved = try? await library.tmdbToken() { token = saved; remember = true }
        }
        .task(id: results.first?.fetchedAt) {
            guard let first = results.first else { return }
            while first.valid() {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
            if !Task.isCancelled { results = []; selected = nil }
        }
        #if KATER_IOS15
        .onChange(of: kind) { _ in results = [] }
        .onChange(of: language) { _ in results = [] }
        .onChange(of: query) { _ in results = [] }
        #else
        .onChange(of: kind) { results = [] }
        .onChange(of: language) { results = [] }
        .onChange(of: query) { results = [] }
        #endif
        .onDisappear { work?.cancel(); token = "" }
        .confirmationDialog("Save this match on this device?", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected
        ) { match in
            Button("Save Match") { save(match) }
            Button("Cancel", role: .cancel) {}
        } message: { match in
            Text(verbatim: match.title + " · TMDB #" + String(match.id))
        }
    }

    private func save(_ value: TMDB.Match?) {
        guard var latest = location, value == nil || (value?.valid() == true && latest.index.allowsIdentification(video)) else { return }
        latest.index.choices[video.id, default: .init()].match = value
        library.store(latest)
        dismiss()
    }

    private func search() {
        guard work == nil, let location, allowed else { return }
        results = []
        message = nil
        let profileID = library.profile.id
        work = Task {
            defer { work = nil }
            do {
                let client = try TMDB(token: token)
                let matches = try await client.search(video, in: location.index, query: query, language: language, kind: kind)
                try Task.checkCancellation()
                guard allowed, library.profile.id == profileID else { return }
                try await library.rememberTMDB(remember ? token : nil)
                try Task.checkCancellation()
                results = matches
                if matches.isEmpty { message = "No matches. Try another title or category." }
            } catch {
                if Task.isCancelled { return }
                switch error as? PlaybackIssue {
                case .rejected: message = "Check the TMDB read token and folder permission."
                case .invalidData: message = "Check the title and language code."
                default: message = (error as? PlaybackIssue ?? .offline).localizedDescription
                }
            }
        }
    }
}

#if !KATER_IOS15
private struct FilePoster: View {
    let location: FileLibrary
    let video: FileIndex.Video
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: "film").font(.title2).foregroundStyle(.secondary) }
        }
        .frame(width: 48, height: 72).clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: video.poster) {
            guard let data = try? await location.image(for: video),
                let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else { return }
            image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 200
            ] as CFDictionary)
        }
    }
}
#endif
