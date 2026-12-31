import MediaCore
import SwiftUI

struct SourceStatusLine<Content: View>: View {
    let status: LocalizedStringKey
    let color: Color
    var checking = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            if checking {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else {
                Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    content
                    Spacer(minLength: 4)
                    detail
                }
                VStack(alignment: .leading, spacing: 2) {
                    content
                    detail
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        #if os(macOS)
            .accessibilityValue(Text(status))
        #endif
    }

    private var detail: some View {
        Text(status).font(.subheadline).foregroundStyle(.primary.opacity(0.80))
            #if os(macOS)
                // The row supplies the state as its value, separate from the provider name.
                .accessibilityHidden(true)
            #endif
    }
}

struct StatusRow: View {
    @Environment(Library.self) private var library
    let source: Source

    private var status: LocalizedStringKey {
        if library.issues[source] == .rejected { return "Sign in" }
        if library.issues[source] != nil { return "Check" }
        if library.loading.contains(source) { return "Checking" }
        return "Online"
    }

    var body: some View {
        SourceStatusLine(
            status: status, color: library.issues[source] == nil ? .green : .orange,
            checking: library.loading.contains(source)
        ) {
            let accounts = library.list(source)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: source.rawValue)
                if accounts.count > 1 {
                    Text("\(accounts.count) connections").font(.subheadline).foregroundStyle(.secondary)
                } else if let name = accounts.first?.name, !name.isEmpty, name != source.rawValue {
                    Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(2).privacySensitive()
                }
            }
        }
    }
}

struct XtreamLoadView: View {
    @ObservedObject var load: XtreamLoad

    private var title: LocalizedStringKey {
        switch load.step {
        case .signingIn: "Signing in…"
        case .groups: "Loading channel groups…"
        case .channels: "Loading channels…"
        case .guide: "Loading TV guide…"
        case .preparing: "Preparing Live TV…"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.headline)
                switch load.step {
                case .guide(let count), .preparing(let count):
                    if count == 1 {
                        Text("1 channel found")
                    } else {
                        Text("\(count, format: .number) channels found")
                    }
                default: EmptyView()
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                Text("Elapsed time")
                Text(load.started, style: .timer).monospacedDigit().fixedSize()
            }
            .accessibilityElement(children: .combine)
            .foregroundStyle(.secondary)
            .font(.subheadline)
            Text("Large channel lists and TV guides can take several minutes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical)
    }
}

struct SourcesView: View {
    let firstSetup: Bool
    let renewal: UUID?
    let opensSettings: Bool
    @State private var expandedSources = false
    @State private var enteredServer = false
    @State private var pairing = false
    @State private var embyCode: String?
    @State private var embyServers: [EmbyConnect.Server] = []
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @State private var selected: Source?
    @State private var address = ""
    @State private var guide = ""
    @State private var username = ""
    @State private var password = ""
    @State private var remember = true
    @State private var message: String?
    @State private var working: Task<Void, Never>?
    @State private var xtreamLoad: XtreamLoad?
    private enum QuickStep {
        case requesting, waiting(String), signingIn
    }
    @State private var quickStep: QuickStep?
    @State private var confirmRemoval = false
    @State private var replacing = false
    @State private var adding = false
    @State private var editing: UUID?
    @State private var name = ""
    @State private var login = false
    @State private var managing = false
    private var prominentTitle: Bool {
        renewal != nil || (firstSetup && selected != nil) || selected == .playlist || selected == .xtream
    }

    private var current: Account? {
        guard let editing else { return nil }
        return library.connections[editing]
    }
    @FocusState private var passwordFocused: Bool
    private var needsLogin: Bool {
        guard selected?.isMediaServer == true, !replacing, let editing else { return false }
        return login || (!managing && library.failures[editing] == .rejected)
    }
    init(initial: Source?, firstSetup: Bool = false, renewal: UUID? = nil, opensSettings: Bool = false) {
        self.firstSetup = firstSetup
        self.renewal = renewal
        self.opensSettings = opensSettings
        _editing = State(initialValue: renewal)
        _login = State(initialValue: renewal != nil)
        _selected = State(initialValue: initial)
        #if DEBUG && os(tvOS) && targetEnvironment(simulator)
            if firstSetup, initial == .jellyfin, ProcessInfo.processInfo.arguments.contains("--invalid-setup-address") {
                _address = State(initialValue: "https://")
            }
        #endif
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
            if initial == .jellyfin, ProcessInfo.processInfo.arguments.contains("--quick-connect-fixture") {
                _address = State(initialValue: "http://127.0.0.1:18792")
            }
        #endif
    }

    var body: some View {
        NavigationStack {
            Form {
                if renewal != nil, current?.source != selected {
                    Text("This connection is no longer available.")
                } else if let xtreamLoad {
                    Section {
                        XtreamLoadView(load: xtreamLoad)
                        Button("Cancel") { working?.cancel() }.tvFormAction()
                    }
                } else if pairing {
                    embySignIn
                } else if let quickStep {
                    quickSignIn(quickStep)
                } else if selected != nil, playback.choice != nil {
                    Text("Stop playback before changing sources.")
                } else if let source = selected {
                    if firstSetup && source == .jellyfin && !enteredServer {
                        serverAddress
                    } else if source == .plex && (needsLogin || replacing || adding || library.list(.plex).isEmpty) {
                        PlexSetup(account: current, changingProfile: replacing, working: $working)
                        if current != nil {
                            Button("Manage Connection") {
                                login = false
                                replacing = false
                                managing = true
                            }.disabled(working != nil)
                        }
                    } else if needsLogin, let current {
                        renew(current)
                    } else if let current, !replacing {
                        manage(current)
                    } else if !adding, !replacing, !library.list(source).isEmpty {
                        picker(source)
                    } else {
                        connection(source)
                    }
                } else {
                    #if os(iOS)
                        if opensSettings {
                            Section { preferenceRows }
                            Section { ReportButton() }
                            Section {
                                DisclosureGroup(isExpanded: $expandedSources) {
                                    MusicSourceLinks { dismiss() }
                                    libraryRows
                                    providers(media: false)
                                } label: {
                                    Label("Sources", systemImage: "externaldrive.connected.to.line.below")
                                }
                            }
                        } else {
                            sourceSections
                        }
                    #else
                        sourceSections
                    #endif
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                    {
                        Text(verbatim: "Kater \(version) (\(build))")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("sources.version")
                    }
                }
                #if os(tvOS)
                    if quickStep == nil {
                        Button(firstSetup ? "Back" : "Done") {
                            if firstSetup { goBack() } else { dismiss() }
                        }
                        .tvFormAction()
                        .disabled(working != nil)
                    }
                #endif
            }
            #if !os(tvOS)
                .formStyle(.grouped)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(selected == nil ? "Done" : "Back") {
                            goBack()
                        }.disabled(working != nil)
                    }
                }
            #endif
            #if os(iOS)
                .scrollDismissesKeyboard(.immediately)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            #if os(tvOS)
                .frame(maxWidth: firstSetup || prominentTitle ? 1120 : nil)
            #endif
            .sourceTitle(LocalizedStringKey(quickStep != nil ? "Quick Connect" : (selected?.rawValue ?? (opensSettings ? "Settings" : "Sources"))),
                         prominent: prominentTitle)
            .interactiveDismissDisabled(working != nil)
        }
        .onDisappear { working?.cancel() }
        .confirmationDialog("Remove this source and its saved listings?", isPresented: $confirmRemoval) {
            Button("Remove Source", role: .destructive) {
                guard let current else { return }
                working = Task {
                    defer { working = nil }
                    await library.disconnect(connection: current.id)
                    if library.connections[current.id] == nil {
                        if renewal != nil { dismiss() } else { select(current.source) }
                    }
                    else { message = PlaybackIssue.keychain.localizedDescription }
                }
            }
        } message: {
            if let current, let journal = library.journals[current.id], !journal.positions.isEmpty {
                Text("This connection has unsent positions. Removing it permanently discards those positions.")
            } else {
                Text("Only this connection and its saved data will be removed.")
            }
        }
    }

    @ViewBuilder private var libraryRows: some View {
        providers(media: true)
        NavigationLink {
            ListeningConnection(audio: library.listening) { dismiss() }
        } label: {
            ListeningSourceLabel(audio: library.listening)
        }.accessibilityIdentifier("source.provider.Audiobookshelf")
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        if !library.requestTargets.isEmpty {
            NavigationLink { RequestDirectory { dismiss() } } label: {
                Label("Request Services", systemImage: "tray.and.arrow.down")
            }.accessibilityIdentifier("request.services")
        }
        #endif
    }

    @ViewBuilder private var preferenceRows: some View {
        NavigationLink { HouseholdView() } label: {
            Label("Profiles", systemImage: "person.2")
        }.disabled(playback.choice != nil)
        if library.cloud.enabled { CloudSettingsLink() }
        NavigationLink { PlaybackSettings() } label: {
            Label("Playback", systemImage: "play.rectangle")
        }
        NavigationLink { LanguageSettings() } label: {
            Label("Language", systemImage: "globe")
        }
        NavigationLink { BrowseSettings() } label: {
            Label("Home & Search", systemImage: "slider.horizontal.3")
        }
        NavigationLink { ServicesSettings() } label: {
            Label("Services & Privacy", systemImage: "hand.raised")
        }
    }

    @ViewBuilder private var sourceSections: some View {
        Section("Music") { MusicSourceLinks { dismiss() } }
        Section("Media Libraries") { libraryRows }
        Section("Live TV") { providers(media: false) }
        Section("Settings") { preferenceRows }
        #if !os(macOS)
            Section { ReportButton() }
        #endif
    }

    private func providers(media: Bool) -> some View {
        ForEach(Source.allCases.filter { $0.isMediaServer == media }) { source in
            Button { select(source) } label: {
                HStack(spacing: 10) {
                    if library.accounts[source] == nil {
                        Label(source.rawValue, systemImage: media ? "film" : "tv")
                        Spacer(minLength: 4)
                    } else {
                        StatusRow(source: source)
                    }
                    #if !os(tvOS)
                        Image(systemName: "chevron.right").font(.caption.bold())
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    #endif
                }
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("source.provider." + source.rawValue)
            #if !os(tvOS)
                .buttonStyle(.plain)
            #endif
        }
    }

    private func goBack() {
        if renewal != nil {
            dismiss()
        } else if firstSetup && enteredServer {
            enteredServer = false
            message = nil
            password = ""
            username = ""
        } else if let selected, adding || editing != nil {
            select(selected)
        } else if selected == nil || (firstSetup && !opensSettings) {
            dismiss()
        } else {
            select(nil)
        }
    }

    private var serverAddress: some View {
        Section {
            TextField("Server URL", text: $address, prompt: Text(verbatim: "https://jellyfin.example.org"))
                .accessibilityIdentifier("source.server")
                .autocorrectionDisabled()
                #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                .onChange(of: address) { _, _ in message = nil }
                .onSubmit { continueToSignIn() }
            if address.lowercased().hasPrefix("http:") { httpWarning }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
            Button("Continue") { continueToSignIn() }
                .tvFormAction()
                .accessibilityIdentifier("setup.continue")
                .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Where is your library?")
                #if os(tvOS)
                    .foregroundStyle(.white.opacity(0.90))
                #endif
        } footer: {
            Text("Enter the address you use to open Jellyfin in a browser. Include the port or base path if your server uses one.")
                #if os(tvOS)
                    .foregroundStyle(.white.opacity(0.90)).font(.callout)
                #endif
        }
    }

    private func continueToSignIn() {
        guard let input = try? Account(source: .jellyfin, address: address) else {
            message = PlaybackIssue.invalidAddress.localizedDescription
            return
        }
        address = input.address.absoluteString
        message = nil
        enteredServer = true
    }

    private var httpWarning: some View {
        Label {
            Text("HTTP sends details unencrypted. Use HTTPS or a trusted local network.")
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .accessibilityLabel("Warning. HTTP sends details unencrypted. Use HTTPS or a trusted local network.")
    }

    @ViewBuilder private func renew(_ account: Account) -> some View {
        Section("Sign in again") {
            LabeledContent("Server", value: account.label)
                .accessibilityIdentifier("renewal.server")
            LabeledContent("Username", value: account.username)
                .accessibilityIdentifier("renewal.username")
            if account.address.scheme?.lowercased() == "http" {
                httpWarning
            }
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($passwordFocused)
                .onAppear { passwordFocused = true }
                .onSubmit { if working == nil { connect(account.source, retry: true) } }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
            if working != nil {
                ProgressView("Signing in…")
                Button("Cancel") { working?.cancel() }
            } else {
                Button("Sign In") { connect(account.source, retry: true) }
                if account.source == .emby { Button("Use Emby Connect") { startPairing() } }
                if account.source == .jellyfin { Button("Use Quick Connect") { startQuickConnect(renewing: account) } }
            }
        }
        if let journal = library.journals[account.id], !journal.positions.isEmpty {
            Text(
                journal.keepsOnDisk
                    ? "Your place is saved on this device. Sign in to sync with this server."
                    : "Sign in to sync your place before quitting."
            )
            .foregroundStyle(.secondary)
        }
        Button("Manage Connection") {
            login = false
            managing = true
            replacing = false
            message = nil
            password = ""
        }.disabled(working != nil)
    }

    @ViewBuilder private func picker(_ source: Source) -> some View {
        Section("Connections") {
            ForEach(library.list(source)) { account in
                Button {
                    editing = account.id
                    name = account.name ?? ""
                    remember = !library.isTemporary(account.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(account.label)
                            if let failure = library.failures[account.id] {
                                Text(LocalizedStringKey(failure.localizedDescription)).font(.caption).foregroundStyle(.secondary)
                            } else if library.isTemporary(account.id) {
                                Text("This session only").font(.caption)
                            }
                        }
                        Spacer()
                        if library.busy.contains(account.id) { ProgressView() }
                        Image(systemName: "chevron.right").font(.caption.bold())
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .contentShape(Rectangle())
                }
                #if !os(tvOS)
                    .buttonStyle(.plain)
                #endif
            }
            Button { adding = true } label: { Label("Add Connection", systemImage: "plus") }
        }
        if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
    }

    @ViewBuilder private func manage(_ account: Account) -> some View {
        Section(account.label) {
            if let issue = library.failures[account.id] { Text(LocalizedStringKey(issue.localizedDescription)) }
            TextField("Connection name", text: $name)
            Button("Rename") {
                working = Task {
                    defer { working = nil }
                    do { try await library.rename(account, to: name); select(account.source) }
                    catch { message = error.localizedDescription }
                }
            }.disabled(name == (account.name ?? ""))
            Button("Refresh") { Task { await library.refresh(connection: account.id) } }
                .disabled(library.busy.contains(account.id))
            if account.source.isMediaServer {
                Button("Sign In Again") { login = true }
                if account.source == .jellyfin, library.failures[account.id] != .rejected {
                    NavigationLink("Authorize Another Device") { QuickConnectApproval(account: account) }
                }
            }
            if account.source == .plex {
                LabeledContent("Plex Profile", value: account.username)
                Button("Switch Plex Profile") { replacing = true }
                Text("Saved titles are local to this connection. Sign in again to change the network route.")
                    .font(.footnote)
            } else {
                Button("Edit Connection") {
                    address = account.address.absoluteString
                    guide = account.guide?.absoluteString ?? ""
                    username = account.username
                    replacing = true
                }
            }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
        }.disabled(working != nil)
        Section {
            Button("Remove Connection", role: .destructive) { confirmRemoval = true }
        }.disabled(working != nil)
    }

    @ViewBuilder private func connection(_ source: Source) -> some View {
        Section(current == nil ? "Connect" : "Edit Connection") {
            if source == .emby && current == nil {
                Button("Use Emby Connect") { startPairing() }
                    .tvFormAction()
                    .disabled(working != nil)
                Text("Pair through emby.media with a code, or enter the server address and local credentials below.")
                    .font(.subheadline)
            }
            if !firstSetup { TextField("Connection name (optional)", text: $name) }
            Group {
                if source == .playlist {
                    SecureField("Playlist URL", text: $address)
                    SecureField("XMLTV URL (optional)", text: $guide)
                } else {
                    if firstSetup && source == .jellyfin {
                        LabeledContent("Server", value: URL(string: address)?.host() ?? "")
                        Text("Use Quick Connect if you're already signed in on another device. Otherwise, enter your Jellyfin username and password.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        TextField("Server URL", text: $address)
                            #if os(iOS)
                                .textContentType(source == .xtream ? .URL : nil)
                                .keyboardType(source == .xtream ? .URL : .default)
                            #endif
                            .accessibilityIdentifier("source.server")
                    }
                    if source == .jellyfin {
                        storageOptions(source)
                        if current == nil {
                            Button("Use Quick Connect") { startQuickConnect() }
                                .tvFormAction()
                                .disabled(address.isEmpty || working != nil)
                                .accessibilityIdentifier("quickConnect.start")
                            Text("Or sign in with a password").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    TextField("Username", text: $username)
                        #if os(iOS)
                            .textContentType(source == .xtream ? .username : nil)
                        #endif
                    SecureField("Password", text: $password)
                        #if os(iOS)
                            .textContentType(source == .xtream ? .password : nil)
                        #endif
                        .accessibilityIdentifier("source.password")
                    if source == .xtream {
                        #if os(iOS)
                            xtreamGuide
                        #else
                            SecureField("XMLTV URL (optional)", text: $guide)
                        #endif
                    }
                }
            }
            .autocorrectionDisabled()
            #if os(iOS) || os(tvOS)
                .textInputAutocapitalization(.never)
            #endif
            if source != .jellyfin { storageOptions(source) }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
            if working != nil {
                ProgressView("Connecting…")
                Button("Cancel") { working?.cancel() }.tvFormAction()
            } else {
                Button(current == nil ? "Connect" : "Save Changes") { connect(source) }
                    .tvFormAction()
                    .disabled(address.isEmpty || (source != .playlist && username.isEmpty))
            }
        }
        if !firstSetup || source != .jellyfin {
            Text(
                source == .playlist
                    ? "Paste the complete playlist address, including https://. A guide is optional."
                    : "Enter the server address including https:// and any port or base path."
            )
            #if os(tvOS)
                .font(firstSetup ? .callout : .footnote)
                .foregroundStyle(firstSetup ? Color.white.opacity(0.90) : Color.secondary)
            #else
                .font(.footnote).foregroundStyle(.secondary)
            #endif
        }
    }

    private var guideAddress: String {
        #if os(iOS)
            if selected == .xtream { return guide.trimmingCharacters(in: .whitespacesAndNewlines) }
        #endif
        return guide
    }

    #if os(iOS)
        // A second secure field can make iOS treat the guide as password confirmation.
        private var xtreamGuide: some View {
            NavigationLink {
                Form {
                    SecureField("XMLTV URL (optional)", text: $guide)
                        .textContentType(.URL).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("source.guide")
                    if guideAddress.lowercased().hasPrefix("http:") {
                        httpWarning
                    }
                }
                .navigationTitle("Guide")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                HStack {
                    Text("XMLTV URL (optional)")
                    if !guideAddress.isEmpty {
                        Spacer()
                        Image(systemName: "checkmark")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityIdentifier("source.guideLink")
            .accessibilityValue(guideAddress.isEmpty ? Text(verbatim: "") : Text("Guide address entered"))
            .disabled(working != nil)
        }
    #endif

    @ViewBuilder private func storageOptions(_ source: Source) -> some View {
        Toggle("Remember on this device", isOn: $remember)
            .tvFormAction()
        if source.isMediaServer && !remember {
            Text("Positions waiting to sync are kept only until you quit.").foregroundStyle(.secondary)
        }
        if address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http:")
            || guideAddress.lowercased().hasPrefix("http:")
        {
            httpWarning
        }
    }

    @ViewBuilder private func quickSignIn(_ step: QuickStep) -> some View {
        Section {
            switch step {
            case .requesting:
                ProgressView("Requesting a code…")
            case .waiting(let code):
                VStack(spacing: 16) {
                    Text(code)
                        .font(.largeTitle.bold().monospacedDigit())
                        .tracking(6)
                        .accessibilityLabel(code.map(String.init).joined(separator: " "))
                        .accessibilityIdentifier("quickConnect.code")
                        .privacySensitive()
                    Text("On a device signed in to the same Jellyfin server, enter this code in Quick Connect.")
                    Text("In Kater, open Manage Sources → Jellyfin → Authorize Another Device.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            case .signingIn:
                ProgressView("Signing in…")
            }
            Button("Cancel", role: .cancel) { working?.cancel() }
                .tvFormAction()
                .accessibilityIdentifier("quickConnect.cancel")
        }
    }

    @ViewBuilder private var embySignIn: some View {
        Section("Emby Connect") {
            if let code = embyCode {
                Text(code).font(.largeTitle.bold().monospacedDigit()).tracking(6).privacySensitive()
                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
                Text("Open https://emby.media/pin on another device. Sign in and enter this code.")
                ProgressView("Waiting for confirmation…")
            } else if embyServers.isEmpty && working != nil {
                ProgressView("Requesting a code…")
            } else if embyServers.isEmpty {
                Text("No HTTPS servers are available. Check the server settings or use a manual connection.")
            } else {
                Text("Choose a trusted HTTPS server. Access is granted only to the selected address.")
                ForEach(embyServers) { server in
                    Button {
                        guard working == nil, playback.choice == nil else { return }
                        let previous = current
                        message = nil
                        working = Task {
                            defer { working = nil }
                            do {
                                try await library.connect(server, remember: remember, renewing: previous)
                                embyServers = []
                                dismiss()
                            } catch {
                                if !Task.isCancelled { message = (error as? PlaybackIssue ?? .invalidData).localizedDescription }
                            }
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(verbatim: server.name)
                            Text(verbatim: server.url.absoluteString).font(.footnote).privacySensitive()
                        }
                    }
                    .tvFormAction()
                    .disabled(working != nil)
                }
                if working != nil { ProgressView("Connecting…") }
            }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
            Button("Cancel", role: .cancel) {
                working?.cancel()
                pairing = false
                embyServers = []
                embyCode = nil
                message = nil
            }
            .tvFormAction()
        }
    }

    private func startPairing() {
        guard working == nil else { return }
        password = ""
        message = nil
        pairing = true
        embyServers = []
        working = Task {
            defer { working = nil; embyCode = nil }
            do {
                let request = EmbyConnect()
                let code = try await request.requestCode()
                try Task.checkCancellation()
                embyCode = code
                let deadline = ContinuousClock.now + .seconds(300)
                while ContinuousClock.now < deadline {
                    try await Task.sleep(for: .seconds(4))
                    if let servers = try await request.servers(after: code) {
                        try Task.checkCancellation()
                        embyServers = servers
                        return
                    }
                }
                message = "Code expired. Request a new code."
            } catch {
                if !Task.isCancelled { message = (error as? PlaybackIssue ?? .invalidData).localizedDescription }
            }
            pairing = false
        }
    }

    private func startQuickConnect(renewing old: Account? = nil) {
        guard working == nil else { return }
        let target = old?.address.absoluteString ?? address
        let previous = current
        password = ""
        message = nil
        quickStep = .requesting
        working = Task {
            defer {
                working = nil
                quickStep = nil
            }
            do {
                let request = try await Jellyfin.QuickConnect(address: target, profileID: library.profile.scopeID)
                try Task.checkCancellation()
                quickStep = .waiting(request.code)
                try await request.waitForApproval()
                try Task.checkCancellation()
                guard previous == current, playback.choice == nil else { return }
                quickStep = .signingIn
                try await library.connect(request, remember: remember, renewing: old, name: name)
                dismiss()
            } catch {
                if !Task.isCancelled { message = quickConnectMessage(error) }
            }
        }
    }

    private func select(_ source: Source?) {
        pairing = false
        embyServers = []
        address = ""
        guide = ""
        username = ""
        password = ""
        message = nil
        replacing = false
        editing = nil
        adding = false
        managing = false
        login = false
        name = ""
        remember = true
        selected = source
    }

    private func connect(_ source: Source, retry: Bool = false) {
        guard working == nil else { return }
        message = nil
        working = Task {
            defer {
                xtreamLoad = nil
                working = nil
            }
            do {
                if retry {
                    guard let current else { throw PlaybackIssue.missing }
                    try await library.renew(password: password, for: current)
                } else {
                    let input = try Account(
                        source: source, address: address, guide: guideAddress, username: username, secret: password,
                        profileID: library.profile.scopeID, name: name)
                    if source == .xtream { xtreamLoad = XtreamLoad() }
                    try await library.connect(input, remember: remember, replacing: current, xtreamLoad: xtreamLoad)
                }
                password = ""
                dismiss()
            } catch {
                if !Task.isCancelled { message = (error as? PlaybackIssue ?? .invalidData).localizedDescription }
            }
        }
    }
}

private func quickConnectMessage(_ error: Error) -> String {
    if let issue = error as? Jellyfin.QuickConnectError { return issue.localizedDescription }
    return (error as? PlaybackIssue ?? .invalidData).localizedDescription
}

private struct QuickConnectApproval: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    let account: Account
    @State private var code = ""
    @State private var message: String?
    @State private var approved = false
    @State private var working: Task<Void, Never>?

    var body: some View {
        Form {
            Section("Jellyfin") {
                LabeledContent("Server", value: account.label)
                LabeledContent("Username", value: account.username)
            }
            if approved {
                Label("Device authorized", systemImage: "checkmark.circle")
                Button("Done") { dismiss() }
            } else {
                Section {
                    Text("Enter the code shown on your other device. Only authorize a sign-in you started.")
                    TextField("Six-digit code", text: $code)
                        .autocorrectionDisabled()
                        .privacySensitive()
                        .disabled(working != nil)
                        #if os(iOS) || os(tvOS)
                            .keyboardType(.numberPad)
                        #endif
                    if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
                    if working != nil {
                        ProgressView("Authorizing…")
                    } else {
                        Button("Authorize Device") { authorize() }
                            .disabled(!Jellyfin.QuickConnect.validCode(code))
                    }
                }
            }
        }
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .navigationTitle("Quick Connect")
        .onDisappear { working?.cancel() }
    }

    private func authorize() {
        guard working == nil, library.connections[account.id] == account else { return }
        message = nil
        working = Task {
            defer { working = nil }
            do {
                try await Jellyfin(account).authorizeQuickConnect(code: code)
                code = ""
                approved = true
            } catch {
                if !Task.isCancelled { message = quickConnectMessage(error) }
            }
        }
    }
}

/// Available offline, including before the first connection.
struct PrivacyButton: View {
    #if os(iOS)
        // Resolve against the presented sheet, which may differ from its opener.
        private static let privacyLinkTint = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 106 / 255, green: 178 / 255, blue: 1, alpha: 1)
                : UIColor(red: 0, green: 100 / 255, blue: 212 / 255, alpha: 1)
        })
    #endif

    var title: LocalizedStringKey = "Privacy in Kater"
    var labelTint: Color?
    @Environment(\.locale) private var privacyLocale
    @State private var showingPrivacy = false

    var body: some View {
        Button {
            showingPrivacy = true
        } label: {
            Label(title, systemImage: "hand.raised")
                .frame(minHeight: 44)
        }
        .tint(labelTint)
        .accessibilityIdentifier("privacy.open")
        #if os(tvOS)
            .fullScreenCover(isPresented: $showingPrivacy) {
                NavigationStack {
                    List { sections }
                        .accessibilityIdentifier("privacy.sections")
                        .modifier(TVPrivacyPage(title: "Privacy in Kater"))
                        .onExitCommand { showingPrivacy = false }
                }
                .preferredColorScheme(.dark)
                .background(Color.black.ignoresSafeArea())
            }
        #else
            .sheet(isPresented: $showingPrivacy) {
                NavigationStack {
                    Form { sections }
                        .formStyle(.grouped)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingPrivacy = false }
                            }
                        }
                        .navigationTitle("Privacy in Kater")
                        #if os(iOS)
                            .navigationBarTitleDisplayMode(.inline)
                        #endif
                }
                #if os(macOS)
                    .frame(width: 540, height: 560)
                #endif
            }
        #endif
    }

    @ViewBuilder private func privacyHeading(_ title: Text) -> some View {
        #if os(iOS)
            title.foregroundStyle(Color(uiColor: UIColor { traits in
                if traits.accessibilityContrast == .high { return .label }
                return traits.userInterfaceStyle == .dark
                    ? UIColor(red: 176 / 255, green: 176 / 255, blue: 185 / 255, alpha: 1)
                    : UIColor(red: 99 / 255, green: 99 / 255, blue: 105 / 255, alpha: 1)
            }))
        #else
            title
        #endif
    }

    @ViewBuilder private var sections: some View {
        Section {
            #if os(tvOS)
                VStack(alignment: .leading) {
                    Text("Privacy policy")
                    Text(verbatim: "player.kater.cloud/app-privacy.html")
                }.privacyReadingRow()
                VStack(alignment: .leading) {
                    Text("Support and source code")
                    Text(verbatim: "player.kater.cloud/support.html")
                }.privacyReadingRow()
            #else
                let anchor = privacyLocale.language.languageCode?.identifier == "de" ? "#de" : ""
                Group {
                    Link("Privacy policy", destination: URL(string: "https://player.kater.cloud/app-privacy.html" + anchor)!)
                        .accessibilityIdentifier("privacy.policy")
                    Link("Support and source code", destination: URL(string: "https://player.kater.cloud/support.html" + anchor)!)
                        .accessibilityIdentifier("privacy.source")
                }
                #if os(iOS)
                .tint(Self.privacyLinkTint)
                #endif
            #endif
        }
        Section(header: privacyHeading(Text("Your connections"))) {
            Text("Kater connects to the servers you choose. Your provider and the hosts of streams, images and guides can see your IP address and requests. Use trusted sources and HTTPS.")
                .privacyReadingRow()
            Text("Your server receives sign-in details. Jellyfin and Emby also receive a device identifier, playback progress and changes to your favourites. Its operator controls how long it keeps this data.")
                .privacyReadingRow()
            Text("Plex receives the pairing request and selected profile. The chosen media server receives a device identifier, media requests, playback progress and watched status. Plex saved titles stay local.")
                .privacyReadingRow()
            Text("A TMDB search sends the title, category, language and read token to TMDB. Matches expire after 180 days. Sharing local playback or rating a file can send its matched ID to Trakt.")
                .privacyReadingRow()
            Text("Trakt is optional for each profile. Sharing can send public movie or series identifiers, episode numbers, playback percentages and watch times. Ratings are sent on request. Unlinking clears local access and pending transfers. Manage past activity on Trakt.")
                .privacyReadingRow()
            Text("Online search in OpenSubtitles is disabled. Previously saved subtitles stay encrypted on this device.")
                .privacyReadingRow()
            Text("Optional community skip lookups send a series ID and episode numbers to the selected service. TheIntroDB.org also receives the runtime. Opening media links contacts the destination shown.")
                .privacyReadingRow()
        }
        Section(header: privacyHeading(Text("Saved on this device"))) {
            Text("If you remember a source, Kater stores access details in Keychain and encrypts local listings and pending playback updates. You can also connect for this session only.")
                .privacyReadingRow()
            #if !os(tvOS)
                Text("Only save media you have permission to copy. Downloads stay in app storage without extra encryption. Deleting a copy leaves the original on the server.")
                Text("Now Playing and notifications can show titles. If you allow it, Shortcuts can read the current title.")
            #else
                Text("If you enable Top Shelf, other people can see titles, artwork and progress on the Apple TV Home Screen. Turn it off in Kater to stop sharing.")
                    .privacyReadingRow()
            #endif
            Text("Remove a source to clear its saved access and cached listings. Your settings stay on the device. Removing a source leaves your account and history on the server.")
                .privacyReadingRow()
        }
        Section(header: privacyHeading(Text("Feedback and diagnostics"))) {
            Text("Kater has no tracking or analytics. The playback report stays on this device until you share it. Apple handles TestFlight feedback and crash reports and can share them with the developer.")
                .privacyReadingRow()
        }
        Section(header: privacyHeading(Text("Credits"))) {
            Text(verbatim: "Kater uses Trakt but is not endorsed or certified by Trakt.")
                .accessibilityIdentifier("credits.trakt")
                .privacyReadingRow()
            VStack(alignment: .leading, spacing: 10) {
                Image("TMDB").resizable().scaledToFit().frame(width: 100).accessibilityLabel("TMDB")
                Text(verbatim: "This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("credits.tmdb")
            .privacyReadingRow()
        }
        Section(header: privacyHeading(Text("Open-source licenses"))) {
            NavigationLink {
                LicenseDocument(resource: "LICENSE", title: "Kater · MPL 2.0")
            } label: {
                Text(verbatim: "Kater · MPL 2.0")
                    .tvFormAction()
            }
            .accessibilityIdentifier("credits.kater")
            #if !KATER_AV_ONLY
                NavigationLink {
                    #if KATER_LGPL
                        LicenseDocument(resource: "PlayerNotices.txt", title: "Playback components")
                    #else
                        LicenseDocument(resource: "DevelopmentNotices.txt", title: "Playback components")
                    #endif
                } label: {
                    Text("Playback components").tvFormAction()
                }
                .accessibilityIdentifier("credits.player")
            #endif
        }
        #if os(tvOS)
            Button { showingPrivacy = false } label: {
                Text("Done").tvFormAction()
            }
        #endif
    }
}

extension View {
    @ViewBuilder func sourceTitle(_ title: LocalizedStringKey, prominent: Bool) -> some View {
        #if os(tvOS)
            if prominent {
                VStack(spacing: 24) {
                    Text(title).font(.title2.bold()).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("setup.title")
                    self
                }
            } else {
                navigationTitle(title)
            }
        #else
            navigationTitle(title)
        #endif
    }
}

private extension View {
    @ViewBuilder func tvFormAction() -> some View {
        #if os(tvOS)
            modifier(TVFormActionFocus())
        #else
            self
        #endif
    }

    @ViewBuilder func privacyReadingRow() -> some View {
        #if os(tvOS)
            self
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .modifier(ReadingFocus())
                .focusable()
        #else
            self
        #endif
    }
}

#if os(tvOS)
    private struct TVPrivacyPage: ViewModifier {
        let title: LocalizedStringKey

        func body(content: Content) -> some View {
            HStack(alignment: .top, spacing: 72) {
                VStack(alignment: .leading, spacing: 24) {
                    Text(verbatim: "Kater").foregroundStyle(.secondary)
                    Text(title).font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(width: 480, alignment: .leading)
                .padding(.top, 60)
                content.frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 48)
        }
    }

    // A native tvOS form can highlight the row in white without inverting its label.
    private struct TVFormActionFocus: ViewModifier {
        @Environment(\.isFocused) private var focused

        func body(content: Content) -> some View {
            content.foregroundStyle(focused ? Color.black : Color.primary)
        }
    }

    private struct ReadingFocus: ViewModifier {
        @Environment(\.isFocused) private var focused

        func body(content: Content) -> some View {
            content.foregroundStyle(Color.white.opacity(focused ? 1 : 0.82))
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.white.opacity(focused ? 0.16 : 0))
                        .padding(.horizontal, -12)
                }
        }
    }
#endif

private struct LicenseDocument: View {
    let resource: String
    let title: LocalizedStringKey
    @State private var paragraphs: [String]?

    var body: some View {
        ScrollView {
            if let paragraphs {
                if paragraphs.isEmpty {
                    Text("This license could not be opened.")
                        .padding()
                } else {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(paragraphs.indices, id: \.self) { index in
                            Text(verbatim: paragraphs[index])
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                                .privacyReadingRow()
                        }
                    }
                    .padding()
                    #if os(macOS)
                        .textSelection(.enabled)
                    #endif
                }
            } else {
                ProgressView()
            }
        }
        .accessibilityIdentifier("credits.document")
        #if os(tvOS)
            .modifier(TVPrivacyPage(title: title))
        #else
            .navigationTitle(title)
        #endif
        .task(id: resource) {
            guard let url = Bundle.main.url(forResource: resource, withExtension: nil),
                  let text = try? String(contentsOf: url, encoding: .utf8) else {
                paragraphs = []
                return
            }
            let sections = text.replacingOccurrences(of: "\r\n", with: "\n")
                .components(separatedBy: "\n\n")
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            #if os(tvOS)
                paragraphs = sections.flatMap(Self.readingBlocks)
            #else
                paragraphs = sections
            #endif
        }
    }

    #if os(tvOS)
        // A single focus move must not jump over a screen of licence terms or contributor names.
        private nonisolated static func readingBlocks(_ paragraph: String) -> [String] {
            var blocks: [String] = []
            var block = ""
            var lines = 0
            var length = 0
            for character in paragraph {
                block.append(character)
                length += 1
                if character.isNewline { lines += 1 }
                if lines == 6 || (length >= 360 && character.isWhitespace) || length == 440 {
                    blocks.append(block)
                    block = ""
                    length = 0
                    lines = 0
                }
            }
            if !block.isEmpty { blocks.append(block) }
            return blocks
        }
    #endif
}

struct ServicesSettings: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var subtitleAccess = false
    #if !os(tvOS)
        @AppStorage("playback.shareCurrentTitle") private var shareTitle = false
    #endif

    var body: some View {
        Form {
            Section("Services") {
                NavigationLink { TraktSettings(session: library.trakt) } label: {
                    Label("Trakt", systemImage: "checkmark.circle")
                }.disabled(playback.choice != nil)
                if subtitleAccess {
                    SubtitleAccessRemoval(configured: $subtitleAccess).disabled(playback.choice != nil)
                }
            }
            #if !os(tvOS)
                if !library.profile.protected {
                    Section("Shortcuts") {
                        Toggle("Allow Shortcuts to Read the Current Title", isOn: $shareTitle)
                    }
                }
            #endif
            Section { PrivacyButton() }
        }
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .navigationTitle("Services & Privacy")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: library.profile.id) {
            subtitleAccess = false
            let available = try? await library.subtitleVault.hasSubtitleAccess()
            if !Task.isCancelled { subtitleAccess = available == true }
        }
    }
}

struct HouseholdView: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var target: HouseholdProfile?
    @State private var pin = ""
    @State private var message = ""
    @State private var working = false

    private func select(_ profile: HouseholdProfile) {
        guard !working else { return }
        working = true
        message = ""
        let submitted = pin
        pin = ""
        Task {
            defer { working = false }
            do {
                try await library.switchProfile(to: profile, pin: submitted, playback: playback)
                target = nil
            }
            catch { message = error.localizedDescription }
        }
    }

    var body: some View {
        Form {
            if library.switching {
                ProgressView()
            } else if library.profiles.isEmpty {
                Text("Couldn’t open profiles. Check Keychain access and try again.")
                Button("Retry") { Task { await library.restore() } }
            } else {
                Section("Choose a Profile") {
                    ForEach(library.profiles) { profile in
                        let current = !library.selectingProfile && library.profile.id == profile.id
                        Button {
                            message = ""
                            pin = ""
                            target = profile.protected ? profile : nil
                            if !profile.protected { select(profile) }
                        } label: {
                            HStack {
                                Image(systemName: profile.protected ? "lock" : "person")
                                    .foregroundStyle(.secondary).accessibilityHidden(true)
                                if profile.id == HouseholdProfile.primary.id && profile.name == HouseholdProfile.primary.name {
                                    Text("Main Profile")
                                } else { Text(verbatim: profile.name) }
                                Spacer()
                                if current {
                                    Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
                                }
                            }.frame(minHeight: 36).contentShape(Rectangle())
                        }
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                        #endif
                        .accessibilityValue(profile.protected ? Text("PIN required") : Text(verbatim: ""))
                        .accessibilityAddTraits(current ? .isSelected : [])
                        .disabled(current)
                        if target?.id == profile.id {
                            SecureField("PIN", text: $pin).onSubmit { if !pin.isEmpty { select(profile) } }
                                #if os(iOS)
                                    .keyboardType(.numberPad)
                                #endif
                            Button("Unlock") { select(profile) }.disabled(pin.isEmpty)
                            Button("Cancel", role: .cancel) { target = nil; pin = ""; message = "" }
                        }
                    }
                    if !message.isEmpty { Text(LocalizedStringKey(message)).foregroundStyle(.secondary) }
                }
                if !library.selectingProfile {
                    Section {
                        NavigationLink("Edit Current Profile") { ProfileEditor(current: library.profile) }
                        NavigationLink("Create Profile") { ProfileEditor() }
                    } footer: {
                        Text("Each profile connects its own sources. A shared server login still shares progress on the server. Use separate server users for independent history.")
                            .font(.subheadline)
                    }
                    if !library.hiddenFilms.isEmpty {
                        Section("Hidden Titles") {
                            ForEach(library.hiddenFilms) { film in
                                Button("Show \(film.name)") { library.hide(film, hidden: false) }
                            }
                        }
                    }
                }
            }
        }
        .disabled(working)
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .navigationTitle("Profiles")
    }
}

private struct ProfileEditor: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    var current: HouseholdProfile?
    @State private var name = ""
    @State private var old = ""
    @State private var pin = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var message = ""

    var body: some View {
        Form {
            Section("Name") { TextField("Name", text: $name) }
            Section {
                if current?.protected == true { SecureField("Current PIN", text: $old) }
                SecureField("Optional new PIN", text: $pin)
                if !pin.isEmpty { SecureField("Repeat new PIN", text: $confirm) }
            } header: {
                Text("PIN")
            } footer: {
                Text("Enter four to eight digits or leave both new PIN fields blank for an unlocked profile. A forgotten PIN cannot be recovered in Kater.")
            }
            #if os(iOS)
                .keyboardType(.numberPad)
            #endif
            if !message.isEmpty { Text(LocalizedStringKey(message)) }
            Button("Save Profile") {
                working = true
                Task {
                    defer { working = false }
                    do {
                        try await library.editProfile(existing: current != nil, name: name, currentPIN: old, pin: pin)
                        dismiss()
                    } catch { message = error.localizedDescription }
                }
            }.disabled(working || name.isEmpty || confirm != pin)
        }
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .onAppear { name = current?.name ?? "" }
        .onChange(of: pin) { _, value in if value.isEmpty { confirm = "" } }
        .navigationTitle("Profile")
    }
}

private struct PlexSetup: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    let account: Account?
    let changingProfile: Bool
    @Binding var working: Task<Void, Never>?
    @State private var remember = true
    @State private var request = PlexPairing()
    @State private var code: String?
    @State private var profiles: [PlexPairing.Profile] = []
    @State private var selected: PlexPairing.Profile?
    @State private var pin = ""
    @State private var servers: [PlexPairing.Server] = []
    @State private var message: String?

    var body: some View {
        Section(account?.label ?? locale.label("Connect Plex")) {
            if let account {
                if changingProfile {
                    Text("Choose another Plex Home profile on the same server. Switching replaces this connection and clears its local choices. Add a separate connection to keep both.")
                } else {
                    Text("Pair again with the same server and profile. For a shared library, ask the owner to confirm access for this profile.")
                }
                Text(verbatim: account.username).privacySensitive()
            } else {
                Toggle("Remember on this device", isOn: $remember)
                    .tvFormAction()
                    .disabled(working != nil)
                if !remember { Text("Unsent positions are lost when this session ends.") }
            }
            if let code {
                Text("Open plex.tv/link on another device and enter this code.")
                Text(verbatim: code).font(.largeTitle.bold().monospacedDigit()).tracking(6).privacySensitive()
                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
            } else if !servers.isEmpty {
                Text("Choose an HTTPS connection. Direct files only. Choose a local address on the same network.")
                ForEach(servers) { server in
                    Button {
                        run {
                            guard playback.choice == nil else { throw PlaybackIssue.busy }
                            try await library.connect(server, pairing: request, remember: remember, renewing: account,
                                                      switchProfile: changingProfile)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(verbatim: server.name + " · " + server.profile)
                            Text(verbatim: locale.label(server.shared ? "Shared" : "Owned") + " · " +
                                locale.label(server.relay ? "Relay" : server.local ? "Local" : "Remote"))
                            Text(verbatim: server.url.absoluteString).font(.footnote).privacySensitive()
                        }
                    }
                    .tvFormAction()
                    .disabled(working != nil)
                }
                Button("Choose Another Profile") { servers = []; selected = nil; message = nil }
                    .tvFormAction()
                    .disabled(working != nil)
            } else if let selected {
                Text(verbatim: selected.name)
                SecureField("Plex Home PIN", text: $pin)
                    #if !os(macOS)
                    .keyboardType(.numberPad)
                    #endif
                Button("Continue") { discover(selected) }
                    .tvFormAction()
                    .disabled(pin.count != 4 || working != nil)
                Button("Choose Another Profile") { self.selected = nil; pin = ""; message = nil }
                    .tvFormAction()
                    .disabled(working != nil)
            } else if !profiles.isEmpty {
                Text("Choose a Plex profile")
                ForEach(profiles) { profile in
                    Button {
                        if profile.protected { selected = profile } else { discover(profile) }
                    } label: {
                        Label(profile.name, systemImage: profile.protected ? "lock" : "person")
                    }
                    .tvFormAction()
                    .disabled(working != nil)
                }
            } else if working == nil {
                Text("Pair with Plex to list available servers. Only the selected server access is saved when remembering a connection.")
                Button("Get Plex Code") { pair() }.tvFormAction()
            }
            if working != nil {
                ProgressView()
                Button("Cancel", role: .cancel) { working?.cancel() }.tvFormAction()
            } else if !profiles.isEmpty {
                Button("Start Over") { reset() }.tvFormAction()
            }
            if let message { Text(LocalizedStringKey(message)).foregroundStyle(.red) }
        }
    }

    private func reset() {
        pin = ""
        code = nil
        servers = []
        profiles = []
        selected = nil
        message = nil
        request = PlexPairing()
    }

    private func pair() {
        reset()
        run {
            let link = try await request.code()
            code = link.value
            defer { code = nil }
            while ContinuousClock.now < link.expires {
                try await Task.sleep(for: .seconds(3))
                if let choices = try await request.profiles(after: link) {
                    try Task.checkCancellation()
                    profiles = choices
                    return
                }
            }
            throw PlaybackIssue.missing
        }
    }

    private func discover(_ profile: PlexPairing.Profile) {
        let entered = pin
        pin = ""
        run {
            let options = try await request.servers(for: profile, pin: entered)
            try Task.checkCancellation()
            servers = options
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard working == nil else { return }
        message = nil
        working = Task {
            defer { working = nil }
            do { try await operation() }
            catch {
                if Task.isCancelled { reset(); return }
                switch error as? PlaybackIssue {
                case .rejected:
                    let name = account?.label ?? selected?.name ?? "Plex"
                    message = String(format: locale.label("%@ denied access. Check the profile, PIN, server sharing and secure connections, then pair again."), name)
                case .missing: message = "The code or server is unavailable. Request another code or choose another address."
                default: message = (error as? PlaybackIssue ?? .invalidData).localizedDescription
                }
            }
        }
    }
}

struct ForgetSubtitleAccessButton: View {
    let remove: () -> Void
    @State private var confirming = false

    var body: some View {
        Button("Forget OpenSubtitles Access", role: .destructive) { confirming = true }
            .confirmationDialog("Forget OpenSubtitles access for this profile?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Forget OpenSubtitles Access", role: .destructive, action: remove)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes your key and sign-in. Saved subtitles stay on this device.")
            }
    }
}

private struct SubtitleAccessRemoval: View {
    @Environment(Library.self) private var library
    @Binding var configured: Bool
    @State private var failed = false
    var body: some View {
        ForgetSubtitleAccessButton {
            let vault = library.subtitleVault
            let profile = library.profile.id
            Task {
                do {
                    try await vault.disconnectSubtitles()
                    if library.profile.id == profile { configured = false }
                } catch { failed = true }
            }
        }
        if failed { Text(LocalizedStringKey(PlaybackIssue.keychain.localizedDescription)) }
    }
}
