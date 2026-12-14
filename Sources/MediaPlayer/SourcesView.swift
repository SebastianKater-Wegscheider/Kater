import MediaCore
import SwiftUI

struct StatusRow: View {
    @Environment(Library.self) private var library
    let source: Source

    private var status: String {
        if library.issues[source] == .rejected { return "Sign in" }
        if library.issues[source] != nil { return "Check" }
        if library.loading.contains(source) { return "Checking" }
        return "Online"
    }

    var body: some View {
        HStack {
            if library.loading.contains(source) {
                ProgressView().controlSize(.small)
            } else {
                Circle().fill(library.issues[source] == nil ? .green : .orange)
                    .frame(width: 9, height: 9).accessibilityHidden(true)
            }
            Text(source.rawValue)
            Spacer()
            Text(LocalizedStringKey(status))
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.80))
        }.accessibilityElement(children: .combine)
    }
}

struct SourcesView: View {
    let firstSetup: Bool
    @State private var enteredServer = false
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
    private enum QuickStep {
        case requesting, waiting(String), signingIn
    }
    @State private var quickStep: QuickStep?
    @State private var confirmRemoval = false
    @State private var replacing = false
    @FocusState private var passwordFocused: Bool
    private var needsLogin: Bool {
        selected == .jellyfin && !replacing && library.accounts[.jellyfin] != nil
            && library.issues[.jellyfin] == .rejected
    }
    init(initial: Source?, firstSetup: Bool = false) {
        self.firstSetup = firstSetup
        _selected = State(initialValue: initial)
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
            if initial == .jellyfin, ProcessInfo.processInfo.arguments.contains("--quick-connect-fixture") {
                _address = State(initialValue: "http://127.0.0.1:18792")
            }
        #endif
    }

    var body: some View {
        NavigationStack {
            Form {
                if let quickStep {
                    quickSignIn(quickStep)
                } else if selected != nil, playback.choice != nil {
                    Text("Stop playback before changing sources.")
                } else if let source = selected {
                    if firstSetup && source == .jellyfin && !enteredServer {
                        serverAddress
                    } else if needsLogin, let account = library.accounts[source] {
                        renew(account)
                    } else {
                        connection(source)
                    }
                } else {
                    Section {
                        ForEach(Source.allCases) { source in
                            Button {
                                select(source)
                            } label: {
                                if library.accounts[source] == nil {
                                    Label(source.rawValue, systemImage: source == .jellyfin ? "film" : "tv")
                                } else {
                                    StatusRow(source: source)
                                }
                            }
                        }
                    } header: {
                        Text("Choose a source")
                    }
                    Section {
                        NavigationLink {
                            PlaybackSettings()
                        } label: {
                            Label("Playback", systemImage: "play.rectangle")
                        }
                        NavigationLink {
                            LanguageSettings()
                        } label: {
                            Label("Language", systemImage: "globe")
                        }
                        NavigationLink {
                            BrowseSettings()
                        } label: {
                            Label("Home & Search", systemImage: "slider.horizontal.3")
                        }
                        PrivacyButton()
                    }
                    Text("Connect a Jellyfin library, a live TV provider, or both. Each works on its own.")
                        .foregroundStyle(.secondary)
                    #if !os(macOS)
                        Section { ReportButton() }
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
                        }.disabled(working != nil)
                    }
                #endif
            }
            #if !os(tvOS)
                .formStyle(.grouped)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(selected == nil || needsLogin ? "Done" : "Back") {
                            goBack()
                        }.disabled(working != nil)
                    }
                }
            #endif
            #if os(iOS)
                .scrollDismissesKeyboard(.immediately)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle(quickStep != nil ? "Quick Connect" : (selected?.rawValue ?? "Sources"))
            .interactiveDismissDisabled(working != nil)
        }
        .onDisappear { working?.cancel() }
        .confirmationDialog("Remove this source and its saved listings?", isPresented: $confirmRemoval) {
            Button("Remove Source", role: .destructive) {
                guard let selected else { return }
                Task {
                    await library.disconnect(selected)
                    select(nil)
                }
            }
        } message: {
            if selected == .jellyfin {
                Text("Removing Jellyfin also deletes any positions waiting to sync on this device.")
            }
        }
    }

    private func goBack() {
        if firstSetup && enteredServer {
            enteredServer = false
            message = nil
            password = ""
            username = ""
        } else if firstSetup || selected == nil || needsLogin {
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
                .accessibilityIdentifier("setup.continue")
                .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Where is your library?")
        } footer: {
            Text("Enter the address you use to open Jellyfin in a browser. Include the port or base path if your server uses one.")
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
            LabeledContent("Username", value: account.username)
            if account.address.scheme?.lowercased() == "http" {
                httpWarning
            }
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($passwordFocused)
                .onAppear { passwordFocused = true }
                .onSubmit { if working == nil { connect(.jellyfin, retry: true) } }
            if let message { Text(message).foregroundStyle(.red).accessibilityLabel("Sign-in failed. " + message) }
            if working != nil {
                ProgressView("Signing in…")
                Button("Cancel") { working?.cancel() }
            } else {
                Button("Sign In") { connect(.jellyfin, retry: true) }
                Button("Use Quick Connect") { startQuickConnect(renewing: account) }
            }
        }
        if let journal = library.history, !journal.positions.isEmpty {
            Text(
                journal.keepsOnDisk
                    ? "Your place is saved on this device. Sign in to sync with Jellyfin."
                    : "Sign in to sync your place before quitting."
            )
            .foregroundStyle(.secondary)
        }
        Button("Manage Connection") {
            replacing = true
            message = nil
            password = ""
        }.disabled(working != nil)
    }

    @ViewBuilder private func connection(_ source: Source) -> some View {
        if let existing = library.accounts[source] {
            Section(existing.label) {
                if let issue = library.issues[source] { Text(issue.localizedDescription) }
                if source == .jellyfin, library.issues[source] != .rejected {
                    NavigationLink("Authorize Another Device") { QuickConnectApproval(account: existing) }
                }
                Button("Refresh") { Task { await library.refresh(source) } }
                Button("Remove Source", role: .destructive) { confirmRemoval = true }
            }
            .disabled(working != nil)
        }
        Section(library.accounts[source] == nil ? "Connect" : "Replace connection") {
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
                            .accessibilityIdentifier("source.server")
                    }
                    if source == .jellyfin {
                        storageOptions(source)
                        Button(library.accounts[source] == nil ? "Use Quick Connect" : "Replace Using Quick Connect") {
                            startQuickConnect()
                        }
                        .disabled(address.isEmpty || working != nil)
                        .accessibilityIdentifier("quickConnect.start")
                        Text("Or sign in with a password").font(.subheadline).foregroundStyle(.secondary)
                    }
                    TextField("Username", text: $username)
                    SecureField("Password", text: $password)
                        .accessibilityIdentifier("source.password")
                    if source == .xtream { SecureField("XMLTV URL (optional)", text: $guide) }
                }
            }
            .autocorrectionDisabled()
            #if os(iOS) || os(tvOS)
                .textInputAutocapitalization(.never)
            #endif
            if source != .jellyfin { storageOptions(source) }
            if let message { Text(message).foregroundStyle(.red).accessibilityLabel("Connection failed. " + message) }
            if working != nil {
                ProgressView("Connecting…")
                Button("Cancel") { working?.cancel() }
            } else {
                Button(library.accounts[source] == nil ? "Connect" : "Replace Source") { connect(source) }
                    .disabled(address.isEmpty || (source != .playlist && username.isEmpty))
            }
        }
        if !firstSetup || source != .jellyfin {
            Text(
                source == .playlist
                    ? "Paste the complete playlist address, including https://. A guide is optional."
                    : "Enter the server address including https:// and any port or base path."
            )
            .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func storageOptions(_ source: Source) -> some View {
        Toggle("Remember on this device", isOn: $remember)
        if source == .jellyfin && !remember {
            Text("Positions waiting to sync are kept only until you quit.").foregroundStyle(.secondary)
        }
        if address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http:")
            || guide.lowercased().hasPrefix("http:")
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
                .accessibilityIdentifier("quickConnect.cancel")
        }
    }

    private func startQuickConnect(renewing old: Account? = nil) {
        guard working == nil else { return }
        let target = old?.address.absoluteString ?? address
        let previous = library.accounts[.jellyfin]?.id
        password = ""
        message = nil
        quickStep = .requesting
        working = Task {
            defer {
                working = nil
                quickStep = nil
            }
            do {
                let request = try await Jellyfin.QuickConnect(address: target)
                try Task.checkCancellation()
                quickStep = .waiting(request.code)
                try await request.waitForApproval()
                try Task.checkCancellation()
                guard previous == library.accounts[.jellyfin]?.id, playback.choice == nil else { return }
                quickStep = .signingIn
                try await library.connect(request, remember: remember, renewing: old)
                dismiss()
            } catch {
                if !Task.isCancelled { message = quickConnectMessage(error) }
            }
        }
    }

    private func select(_ source: Source?) {
        address = ""
        guide = ""
        username = ""
        password = ""
        message = nil
        replacing = false
        selected = source
    }

    private func connect(_ source: Source, retry: Bool = false) {
        guard working == nil else { return }
        message = nil
        working = Task {
            defer { working = nil }
            do {
                if retry {
                    try await library.renew(password: password)
                } else {
                    let input = try Account(
                        source: source, address: address, guide: guide, username: username, secret: password)
                    try await library.connect(input, remember: remember)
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
                    if let message { Text(message).foregroundStyle(.red) }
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
        guard working == nil, library.accounts[.jellyfin]?.id == account.id else { return }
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
    @State private var showingPrivacy = false

    var body: some View {
        Button {
            showingPrivacy = true
        } label: {
            Label("Privacy in Kater", systemImage: "hand.raised")
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("privacy.open")
        .sheet(isPresented: $showingPrivacy) {
            NavigationStack {
                Form {
                    Section("Your connections") {
                        Text("Kater connects to the servers you choose. Your provider and the hosts of streams, images and guides can see your IP address and requests. Use trusted sources and HTTPS.")
                        Text("Your server receives sign-in details. Jellyfin also receives a device identifier, playback progress and changes to your favourites. Its operator controls how long it keeps this data.")
                    }
                    Section("Saved on this device") {
                        Text("If you remember a source, Kater stores access details in Keychain and encrypts local listings and pending playback updates. You can also connect for this session only.")
                        Text("Remove a source to clear its saved access and cached listings. Your settings stay on the device. Removing a source leaves your account and history on the server.")
                    }
                    Section("Feedback and diagnostics") {
                        Text("Kater has no tracking or analytics. The playback report stays on this device until you share it. Apple handles TestFlight feedback and crash reports and can share them with the developer.")
                    }
                    #if KATER_LGPL
                        NavigationLink("Open-source licenses") {
                            PlayerLicenses()
                        }
                    #endif
                    #if os(tvOS)
                        Button("Done") { showingPrivacy = false }
                    #endif
                }
                #if !os(tvOS)
                    .formStyle(.grouped)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showingPrivacy = false }
                        }
                    }
                #endif
                .navigationTitle("Privacy in Kater")
            }
            #if os(macOS)
                .frame(width: 540, height: 560)
            #endif
        }
    }
}

#if KATER_LGPL
    private struct PlayerLicenses: View {
        private let paragraphs: [String] = {
            guard let url = Bundle.main.url(forResource: "PlayerNotices", withExtension: "txt"),
                let notices = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return notices.components(separatedBy: "\n\n").filter { !$0.isEmpty }
        }()

        var body: some View {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(paragraphs.indices, id: \.self) { index in
                        Text(verbatim: paragraphs[index])
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding()
            }
            #if os(tvOS)
                .focusable()
            #endif
            .navigationTitle("Open-source licenses")
        }
    }
#endif
