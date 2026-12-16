#if !os(tvOS)
import ImageIO
import MediaCore
import SwiftUI
import UniformTypeIdentifiers

struct FilesBrowser: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var reconnecting: FileLibrary?
    @State private var removing: FileLibrary?
    @State private var message: String?
    @State private var work: Task<Void, Never>?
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
                Section {
                    Button {
                        reconnecting = nil
                        importing = true
                    } label: { Label("Open File or Folder", systemImage: "folder.badge.plus") }
                    .disabled(work != nil).accessibilityIdentifier("files.open")
                    Button {
                        reconnecting = nil
                        davAddress = ""
                        davUsername = ""
                        davPassword = ""
                        showDAV = true
                    } label: { Label("Connect WebDAV", systemImage: "externaldrive.connected.to.line.below") }
                    .disabled(work != nil)
                    if hasToken {
                        Button("Forget TMDB Token", role: .destructive) {
                            Task {
                                do { try await library.rememberTMDB(nil); hasToken = false }
                                catch { message = PlaybackIssue.keychain.localizedDescription }
                            }
                        }
                    }
                    if work != nil {
                        ProgressView("Opening media…")
                        Button("Cancel") { work?.cancel() }
                    }
                    if let message { Text(message).foregroundStyle(.secondary) }
                    if !library.fileLibraries.isEmpty { Toggle("Favourites only", isOn: $onlyFavourites) }
                } footer: {
                    Text("Selected locations and viewing positions are saved on this device. Removing a location leaves the original files untouched.")
                }
                if !library.offlineCopies.isEmpty {
                    Section("Downloads") {
                        ForEach(library.offlineCopies) { copy in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(copy.film.name).font(.headline)
                                Text([copy.film.subtitle, library.account(for: copy.film)?.label ?? ""]
                                    .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
                                DownloadControls(film: copy.film) { dismiss() }
                            }
                        }
                    }
                }
                ForEach(library.fileLibraries) { location in
                    Section(location.name) {
                        controls(location)
                        let items = location.index.videos.filter { video in
                            let choices = location.index.choices[video.id]
                            let state = choices ?? .init()
                            let name = (video.displaySeries(state) ?? "") + " " + video.displayTitle(state) + " " + video.title
                            return (!onlyFavourites || choices?.favourite == true)
                                && (search.isEmpty || name.localizedStandardContains(search))
                        }
                        if items.isEmpty { Text("No matching videos").foregroundStyle(.secondary) }
                        ForEach(items) { video in row(location, video) }
                    }.disabled(work != nil)
                }
            }
            .searchable(text: $search, prompt: "Search files")
            .navigationTitle("Files")
            .task { hasToken = (try? await library.tmdbToken()) != nil }
            .sheet(item: $identification, onDismiss: {
                Task { hasToken = (try? await library.tmdbToken()) != nil }
            }) { input in
                IdentifyFile(locationID: input.id, video: input.video)
            }
            .sheet(isPresented: $showDAV, onDismiss: { davPassword = "" }) {
                NavigationStack {
                    Form {
                        Section {
                            TextField("HTTPS folder URL", text: $davAddress)
                                .disabled(reconnecting != nil)
                            TextField("Username", text: $davUsername)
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
                    .formStyle(.grouped)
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
        .fileImporter(isPresented: $importing, allowedContentTypes: allowed) { result in
            if case .success(let url) = result { scan(url, replacing: reconnecting) }
            else { message = "Access was not granted. Select the location again." }
        }
        .onAppear { if let dropped { scan(dropped, replacing: nil) } }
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
                Text(item.link.destination + (item.link.kind == .strmlnk ? " · External progress is not reported." : ""))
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

    private func controls(_ location: FileLibrary) -> some View {
        Menu("Manage Location") {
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
                if let source = location.webDAV {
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
                library.store(updated)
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
                else if let url { next = try await FileLibrary(opening: url) }
                else { return }
                try Task.checkCancellation()
                library.store(next)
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

struct DownloadControls: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var removing = false
    @State private var message = ""
    let film: Film
    var started: () -> Void = {}

    var body: some View {
        let saved = library.shelf(for: film)?.downloads?[film.itemID]
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let count = library.received[film.id] {
                    if let saved { ProgressView(value: Double(count), total: Double(saved.bytes)) }
                    else { ProgressView() }
                    Button("Pause") { library.pauseDownload(film) }
                } else if let saved, saved.digest != nil {
                    Button {
                        Task {
                            do {
                                let file = try await library.openDownload(saved)
                                started()
                                playback.play(.file(file))
                            } catch { message = error.localizedDescription }
                        }
                    } label: { Label("Play Offline", systemImage: "play.circle") }
                } else {
                    Button { library.download(film) } label: {
                        Label(saved == nil ? "Download Original" : "Resume Download", systemImage: "arrow.down.circle")
                    }
                }
                if let saved {
                    Text(ByteCountFormatter.string(fromByteCount: saved.bytes, countStyle: .file)).font(.caption)
                    Button(role: .destructive) { removing = true } label: {
                        Label(saved.digest == nil ? "Cancel Download" : "Delete Download", systemImage: "trash")
                            .labelStyle(.iconOnly)
                    }.disabled(playback.choice != nil)
                        .confirmationDialog("Remove this download from the device?", isPresented: $removing) {
                            Button("Remove Download", role: .destructive) {
                                Task {
                                    do { try await library.removeDownload(saved) }
                                    catch { message = error.localizedDescription }
                                }
                            }
                        }
                }
            }.buttonStyle(.borderless)
            if let problem = library.downloadErrors[film.id] { Text(problem).font(.caption) }
            if !message.isEmpty { Text(message).font(.caption) }
            if saved == nil {
                Text("Keep Kater open while downloading. Only embedded audio and subtitles are included.").font(.caption)
            }
        }
    }
}

private struct IdentifyFile: View {
    @Environment(Library.self) private var library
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
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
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
                    Text("Subfolders stay private. Search sends the title below, category and language to TMDB. A saved match remains available offline. Existing local descriptions and title edits take priority.")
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
                    if let message { Text(verbatim: message).foregroundStyle(.secondary) }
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
            .formStyle(.grouped)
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
        .onChange(of: kind) { results = [] }
        .onChange(of: language) { results = [] }
        .onChange(of: query) { results = [] }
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
        guard var latest = location, value == nil || latest.index.allowsIdentification(video) else { return }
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
