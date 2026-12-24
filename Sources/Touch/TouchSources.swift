// SPDX-License-Identifier: MPL-2.0
import MediaCore
import enum MediaCore.ContinuousClock
import SwiftUI
import UniformTypeIdentifiers

struct TouchSetup: View {
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var type
    @State private var provider: TouchProvider?
    @State private var privacy = false

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 10)
                    if height != .compact {
                        Image("KaterMark").resizable().scaledToFit()
                            .frame(width: 104, height: 104)
                            .frame(height: 72)
                            .padding(.bottom, 12)
                            .accessibilityHidden(true)
                    }
                    Text("Kater").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Choose your first source.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .accessibilityIdentifier("welcome.introduction")
                    choices.padding(.top, height == .compact ? 12 : 22)
                    Spacer(minLength: 14)
                    Button { privacy = true } label: {
                        Label("Privacy", systemImage: "hand.raised")
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .font(.footnote).buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityIdentifier("privacy.open")
                }
                .frame(maxWidth: 480, minHeight: space.size.height)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(TouchBackTitle())
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(destination: TouchSettings()) {
                    Label("Profiles & Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                }.accessibilityIdentifier("welcome.settings")
            }
        }
        .sheet(item: $provider) { kind in
            NavigationView {
                TouchLogin(kind: kind).toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { provider = nil } }
                }
            }.navigationViewStyle(.stack).touchReviewSize()
        }
        .sheet(isPresented: $privacy) { TouchPrivacy().touchReviewSize() }
    }

    private var choices: some View {
        VStack(spacing: 0) {
            Menu {
                Button("Jellyfin") { provider = .server(.jellyfin) }
                Button("Emby") { provider = .server(.emby) }
                Button("Plex") { provider = .server(.plex) }
                Button("Audiobookshelf") { provider = .books }
            } label: {
                row("Media Server", detail: "Jellyfin, Emby, Plex and more", symbol: "server.rack")
            }.accessibilityIdentifier("welcome.media")
            Divider().padding(.leading, type.isAccessibilitySize ? 13 : 46)
            Menu {
                Button("M3U playlist") { provider = .server(.playlist) }
                Button("Xtream Codes") { provider = .server(.xtream) }
            } label: {
                row("Live TV", detail: "M3U or Xtream Codes", symbol: "tv")
            }.accessibilityIdentifier("welcome.live")
            Divider().padding(.leading, type.isAccessibilitySize ? 13 : 46)
            NavigationLink(destination: TouchFiles()) {
                row("Files & Folders", detail: "On this device or on the network", symbol: "folder", menu: false)
            }.accessibilityIdentifier("welcome.files")
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 23, style: .continuous))
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey,
                     symbol: String, menu: Bool = true) -> some View {
        HStack(spacing: 9) {
            if !type.isAccessibilitySize {
                Image(systemName: symbol).font(.title3).frame(width: 24).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: menu ? "chevron.up.chevron.down" : "chevron.forward")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 13).padding(.vertical, 11)
        .frame(minHeight: 71)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct TouchPrivacy: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        let anchor = locale.languageCode == "de" ? "#de" : ""
        NavigationView {
            Form {
                Link("Privacy policy", destination: URL(string: "https://player.kater.cloud/app-privacy.html" + anchor)!)
                Link("Support and source code", destination: URL(string: "https://player.kater.cloud/support.html" + anchor)!)
                Section("Your connections") {
                    Text("Kater connects to the servers you choose. Your provider and the hosts of streams, images and guides can see your IP address and requests. Use trusted sources and HTTPS.")
                    Text("Your server receives sign-in details. Jellyfin and Emby also receive a device identifier, playback progress and changes to your favourites. Its operator controls how long it keeps this data.")
                    Text("Plex receives the pairing request and selected profile. The chosen media server receives a device identifier, media requests, playback progress and watched status. Plex saved titles stay local.")
                }
                Section("Saved on this device") {
                    Text("If you remember a source, Kater stores access details in Keychain and encrypts local listings and pending playback updates. You can also connect for this session only.")
                    Text("Only save media you have permission to copy. Downloads stay in app storage without extra encryption. Deleting a copy leaves the original on the server.")
                }
            }
            .navigationTitle("Privacy in Kater").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }.navigationViewStyle(.stack)
    }
}

struct TouchSources: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var audio: Listening
    @State private var remove: Account?
    @State private var removeBooks = false

    var body: some View {
        List {
            NavigationLink("Add source") { TouchSetup() }
            ForEach(library.ordered) { account in
                Section {
                    TouchRow(title: account.label, detail: account.source.rawValue)
                    if let issue = library.failures[account.id] { Text(verbatim: touchMessage(issue)) }
                    if library.busy.contains(account.id) { ProgressView() }
                    else {
                        Button("Refresh") { Task { await library.refresh(connection: account.id) } }
                        NavigationLink("Sign in again") { TouchLogin(kind: .server(account.source), old: account) }
                        Button("Remove Source", role: .destructive) { remove = account }
                    }
                }
            }
            if audio.connection != nil {
                Section("Audiobookshelf") {
                    Button("Refresh") { Task { await audio.refresh(force: true) } }
                    Button("Remove Source", role: .destructive) { removeBooks = true }
                        .confirmationDialog("Remove Audiobookshelf and its downloads?", isPresented: $removeBooks,
                                            titleVisibility: .visible) {
                            Button("Remove Source", role: .destructive) {
                                Task {
                                    do { try await audio.remove() }
                                    catch { library.actionError = touchMessage(error) }
                                }
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
            NavigationLink("Files and folders") { TouchFiles() }
        }
        .navigationTitle("Sources")
        .background(TouchBackTitle())
        .confirmationDialog("Remove source and its local data?",
                            isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
                            titleVisibility: .visible, presenting: remove) { account in
            Button("Remove Source", role: .destructive) { Task { await library.disconnect(connection: account.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { account in Text(verbatim: account.label) }
    }
}

private enum TouchProvider: Equatable, Identifiable {
    var id: String { name }
    case server(Source), books, webDAV, smb, nfs

    var name: String {
        switch self {
        case .server(let source): source.rawValue
        case .books: "Audiobookshelf"
        case .webDAV: "WebDAV"
        case .smb: "SMB"
        case .nfs: "NFS"
        }
    }
}

private struct TouchLogin: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let kind: TouchProvider
    var old: Account?
    @State private var address = ""
    @State private var path = ""
    @State private var name = ""
    @State private var username = ""
    @State private var secret = ""
    @State private var remember = true
    @State private var message: String?
    @State private var work: Task<Void, Never>?
    @State private var code: String?
    @State private var plex = PlexPairing()
    @State private var profiles: [PlexPairing.Profile] = []
    @State private var servers: [PlexPairing.Server] = []
    @State private var emby: [EmbyConnect.Server] = []
    @State private var pin = ""

    var body: some View {
        Form {
            if let message { Text(verbatim: message).foregroundColor(.red) }
            if work != nil {
                if let code {
                    if kind == .server(.plex) { Text("Open plex.tv/link on another device and enter this code.") }
                    if kind == .server(.emby) { Text("Open https://emby.media/pin on another device. Sign in and enter this code.") }
                    if kind == .server(.jellyfin) { Text("Enter this code in Jellyfin Quick Connect.") }
                    Text(verbatim: code).font(.title2.monospacedDigit())
                }
                ProgressView()
                Button("Cancel", role: .cancel) { work?.cancel() }
            } else if !servers.isEmpty || !profiles.isEmpty || !emby.isEmpty {
                serverChoices
            } else {
                if case .server = kind, old == nil { Toggle("Remember sign-in", isOn: $remember) }
                if kind != .server(.plex) { fields }
                if kind == .server(.plex) || kind == .server(.emby) {
                    Button("Link with a code") { run { try await pair() } }
                }
                if kind == .server(.jellyfin) {
                    Button("Use Quick Connect") {
                        run {
                            let request = try await Jellyfin.QuickConnect(address: address, profileID: library.profile.scopeID)
                            code = request.code
                            try await request.waitForApproval()
                            try Task.checkCancellation()
                            try await library.connect(request, remember: remember, renewing: old, name: name)
                            dismiss()
                        }
                    }.disabled(address.isEmpty)
                }
            }
        }
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let old, address.isEmpty {
                address = old.address.absoluteString
                username = old.username
                name = old.name ?? ""
            }
        }
        .onDisappear { work?.cancel(); secret = ""; pin = "" }
    }

    @ViewBuilder private var fields: some View {
        Section {
            if kind == .smb || kind == .nfs {
                TextField("Host", text: $address)
                TextField(kind == .nfs ? "Export path" : "Share", text: $path)
            } else {
                TextField("Server address", text: $address).keyboardType(.URL).accessibilityIdentifier("touch.address")
            }
            if kind != .server(.playlist) && kind != .nfs {
                TextField("Username", text: $username).textContentType(.username).accessibilityIdentifier("touch.user")
                SecureField("Password", text: $secret).textContentType(.password).accessibilityIdentifier("touch.password")
            }
            if case .server(let source) = kind {
                if !source.isMediaServer { TextField("Guide URL", text: $path).keyboardType(.URL) }
                TextField("Name", text: $name)
            }
        }.textInputAutocapitalization(.never).disableAutocorrection(true)
        Button("Connect") { run { try await connect() } }.disabled(address.isEmpty)
    }

    @ViewBuilder private var serverChoices: some View {
        if servers.isEmpty {
            if profiles.contains(where: \.protected) { SecureField("PIN", text: $pin).keyboardType(.numberPad) }
            ForEach(profiles) { profile in
                Button(profile.name) {
                    run {
                        defer { pin = "" }
                        servers = try await plex.servers(for: profile, pin: pin)
                        if servers.isEmpty { throw PlaybackIssue.missing }
                    }
                }
            }
        }
        ForEach(servers) { server in
            Button {
                run {
                    try await library.connect(server, pairing: plex, remember: remember, renewing: old, switchProfile: false)
                    dismiss()
                }
            } label: { TouchRow(title: server.name, detail: server.url.host ?? "") }
        }
        ForEach(emby) { server in
            Button(server.name) {
                run {
                    try await library.connect(server, remember: remember, renewing: old)
                    dismiss()
                }
            }
        }
        Button("Cancel", role: .cancel) { servers = []; profiles = []; emby = []; pin = "" }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        message = nil
        work = Task {
            defer { work = nil; code = nil; secret = "" }
            do { try await operation() }
            catch { if !Task.isCancelled { message = touchMessage(error) } }
        }
    }

    private func pair() async throws {
        if kind == .server(.plex) {
            plex = PlexPairing()
            let link = try await plex.code()
            code = link.value
            while ContinuousClock.now < link.expires {
                try await Task.sleep(nanoseconds: 3_000_000_000)
                if let options = try await plex.profiles(after: link) {
                    try Task.checkCancellation()
                    guard !options.isEmpty else { throw PlaybackIssue.missing }
                    profiles = options
                    return
                }
            }
        } else {
            let client = EmbyConnect()
            let link = try await client.requestCode()
            code = link
            let deadline = ContinuousClock.now + .seconds(300)
            while ContinuousClock.now < deadline {
                try await Task.sleep(nanoseconds: 4_000_000_000)
                if let options = try await client.servers(after: link) {
                    try Task.checkCancellation()
                    guard !options.isEmpty else { throw PlaybackIssue.missing }
                    emby = options
                    return
                }
            }
        }
        throw PlaybackIssue.startupTimeout
    }

    private func connect() async throws {
        let folder: FileLibrary
        switch kind {
        case .server(let source):
            if let old {
                try await library.renew(password: secret, for: old)
            } else {
                let input = try Account(source: source, address: address, guide: path, username: username,
                                        secret: secret, profileID: library.profile.scopeID, name: name)
                try await library.connect(input, remember: remember)
            }
            dismiss()
            return
        case .books:
            let client = try await Audiobookshelf.login(address: address, username: username, password: secret)
            let catalogue = try await client.catalogue()
            try Task.checkCancellation()
            try await library.listening.connect(client, catalogue: catalogue)
            dismiss()
            return
        case .webDAV:
            folder = try await FileLibrary(webDAV: WebDAV(address: address, username: username, password: secret))
        case .smb:
            let share = try SMBShare(host: address, share: path, username: username.isEmpty ? nil : username,
                                     password: secret.isEmpty ? nil : secret)
            folder = try await FileLibrary(share: .smb(share))
        case .nfs:
            folder = try await FileLibrary(share: .nfs(NFSShare(host: address, exportPath: path)))
        }
        try Task.checkCancellation()
        library.store(folder)
        dismiss()
    }
}

struct TouchFiles: View {
    @EnvironmentObject private var library: Library
    @State private var choose = false
    @State private var task: Task<Void, Never>?
    @State private var issue: String?

    @State private var hasToken = false
    @State private var clearingMatches = false
    @State private var forgetToken = false

    var body: some View {
        List {
            ForEach(library.fileLibraries) { folder in
                NavigationLink(folder.name) { TouchFolder(folder: folder) }
            }
            Section("Add source") {
                if let issue { Text(verbatim: issue) }
                if task != nil {
                    ProgressView()
                    Button("Cancel") { task?.cancel() }
                } else {
                    Button("Choose Folder") { choose = true }
                    NavigationLink("WebDAV") { TouchLogin(kind: .webDAV) }
                    NavigationLink("NFS") { TouchLogin(kind: .nfs) }
                    if SMBShare.available { NavigationLink("SMB") { TouchLogin(kind: .smb) } }
                }
            }
            if hasToken || library.hasTMDBMatches {
                Section("TMDB") {
                    if library.hasTMDBMatches {
                        Button("Clear All TMDB Matches", role: .destructive) { clearingMatches = true }
                            .disabled(task != nil)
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
                                        catch { issue = touchMessage(PlaybackIssue.keychain) }
                                    }
                                }
                                Button("Cancel", role: .cancel) {}
                            }
                    }
                }
            }
        }
        .navigationTitle("Files and folders")
        .background(TouchBackTitle())
        .task { hasToken = (try? await library.tmdbToken()) != nil }
        .fileImporter(isPresented: $choose, allowedContentTypes: [.folder]) { result in
            issue = nil
            task = Task {
                defer { task = nil }
                do {
                    let folder = try await FileLibrary(opening: result.get())
                    try Task.checkCancellation()
                    library.store(folder)
                } catch { if !Task.isCancelled { issue = touchMessage(error) } }
            }
        }
        .onDisappear { task?.cancel() }
    }
}

struct TouchFolder: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @Environment(\.dismiss) private var dismiss
    let folder: FileLibrary
    @State var query = ""
    @Environment(\.openURL) private var openURL
    @State private var identification: FileIndex.Video?
    @State private var editing: FileIndex.Video?
    @State private var favouritesOnly = false
    @State private var pending: Handoff?

    private struct Handoff {
        let link: MediaLink
        let video: FileIndex.Video
        let subtitles: String?
        let reset: Bool
    }

    @State private var remove = false
    @State private var opening: Task<Void, Never>?

    var body: some View {
        let current = library.fileLibraries.first(where: { $0.id == folder.id }) ?? folder
        List {
            if opening != nil {
                ProgressView()
                Button("Cancel") { opening?.cancel() }
            }
            Toggle("Favourites only", isOn: $favouritesOnly)
            let matches = current.index.videos.filter { video in
                let choice = current.index.choices[video.id] ?? .init()
                return (!favouritesOnly || choice.favourite) && (query.isEmpty
                    || video.displayTitle(choice).localizedStandardContains(query)
                    || video.displaySeries(choice)?.localizedStandardContains(query) == true)
            }
            if matches.isEmpty { Text("No results") }
            ForEach(matches) { video in
                row(current, video: video).disabled(opening != nil)
            }
            Button("Remove Folder", role: .destructive) { remove = true }
                .confirmationDialog("Remove this folder from Kater?", isPresented: $remove, titleVisibility: .visible) {
                    Button("Remove Folder", role: .destructive) { library.removeFiles(folder.id); dismiss() }
                    Button("Cancel", role: .cancel) {}
                }
        }
        .searchable(text: $query)
        .navigationTitle(current.name)
        .background(TouchBackTitle())
        .onDisappear { opening?.cancel() }
        .refreshable {
            do {
                let refreshed = try await current.rescanning()
                try Task.checkCancellation()
                if library.fileLibraries.contains(where: { $0.id == folder.id }) { library.store(refreshed) }
            } catch { if !Task.isCancelled { library.actionError = touchMessage(error) } }
        }
        .sheet(item: $identification) { video in
            IdentifyFile(locationID: folder.id, video: video)
        }
        .sheet(item: $editing) { video in
            TouchFileName(folder: folder.id, video: video,
                          name: current.index.choices[video.id]?.correctedTitle ?? video.title)
        }
        .confirmationDialog("Open this destination?", isPresented: Binding(get: { pending != nil },
            set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { item in
            if item.link.kind == .strmlnk {
                Button("Open in Another App") {
                    openURL(item.link.url) { accepted in
                        if !accepted { library.actionError = "No app could open this link." }
                    }
                }
            } else {
                Button("Play Stream") {
                    open(current, item.video, subtitles: item.subtitles, reset: item.reset, confirmed: item.link)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(verbatim: item.link.destination)
            if item.link.kind == .strmlnk { Text("External progress is not reported.") }
        }
    }

    private func row(_ current: FileLibrary, video: FileIndex.Video) -> some View {
        let choice = current.index.choices[video.id] ?? .init()
        return HStack {
            Button { open(current, video) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    TouchRow(title: video.displayTitle(choice), detail: video.displaySeries(choice) ?? "")
                    if choice.seconds > 0 { Text("Resume at \(choice.seconds.timestamp)").font(.caption) }
                    if let info = video.overview ?? choice.match?.overview { Text(verbatim: info).font(.caption).lineLimit(3) }
                    let scores = video.scores(choice)
                    if !scores.isEmpty { Text(verbatim: scores.map(\.label).joined(separator: " · ")).font(.caption) }
                }
            }.buttonStyle(.plain)
            if choice.favourite { Image(systemName: "star.fill").foregroundColor(.orange) }
            Menu {
                Button(choice.favourite ? "Remove Favourite" : "Add Favourite") {
                    var updated = current
                    updated.index.choices[video.id, default: .init()].favourite.toggle()
                    library.store(updated)
                }
                Button("Edit Title") { editing = video }
                if video.link == nil && video.identifiers.isEmpty {
                    Button(choice.match == nil ? "Identify with TMDB…" : "Review TMDB Match…") { identification = video }
                }
                if choice.seconds > 0 { Button("Start Over") { open(current, video, reset: true) } }
                ForEach(video.subtitles.filter { ["srt", "vtt"].contains(($0 as NSString).pathExtension.lowercased()) },
                        id: \.self) { path in
                    Button("Play with \((path as NSString).lastPathComponent)") { open(current, video, subtitles: path) }
                }
            } label: {
                Label("File Options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }.buttonStyle(.borderless)
        }
    }

    private func open(_ current: FileLibrary, _ video: FileIndex.Video, subtitles: String? = nil,
                      reset: Bool = false, confirmed: MediaLink? = nil) {
        opening = Task {
            defer { opening = nil }
            do {
                if video.link != nil && confirmed == nil {
                    let link = try await current.destination(for: video)
                    try Task.checkCancellation()
                    pending = Handoff(link: link, video: video, subtitles: subtitles, reset: reset)
                } else {
                    let file = try await current.open(video, subtitles: subtitles, confirmed: confirmed)
                    try Task.checkCancellation()
                    playback.play(.file(file), at: reset ? 0 : nil)
                }
            } catch { if !Task.isCancelled { library.actionError = touchMessage(error) } }
        }
    }
}

private struct TouchFileName: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: Library
    let folder: UUID
    let video: FileIndex.Video
    @State var name: String

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $name)
                Button("Save") {
                    guard var updated = library.fileLibraries.first(where: { $0.id == folder }) else { return }
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    updated.index.choices[video.id, default: .init()].correctedTitle = trimmed.isEmpty ? nil : trimmed
                    library.store(updated)
                    dismiss()
                }
            }.navigationTitle("Edit Title")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
