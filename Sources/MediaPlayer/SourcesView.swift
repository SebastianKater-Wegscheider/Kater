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
    @State private var confirmRemoval = false
    @State private var replacing = false
    @FocusState private var passwordFocused: Bool
    private var needsLogin: Bool {
        selected == .jellyfin && !replacing && library.accounts[.jellyfin] != nil
            && library.issues[.jellyfin] == .rejected
    }
    init(initial: Source?) { _selected = State(initialValue: initial) }

    var body: some View {
        NavigationStack {
            Form {
                if selected != nil, playback.choice != nil {
                    Text("Stop playback before changing sources.")
                } else if let source = selected {
                    if needsLogin, let account = library.accounts[source] {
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
                    }
                    Text("Connect a Jellyfin library, a live TV provider, or both. Each works on its own.")
                        .foregroundStyle(.secondary)
                    #if !os(macOS)
                        Section { ReportButton() }
                    #endif
                }
                #if os(tvOS)
                    Button("Done") { dismiss() }
                #endif
            }
            #if !os(tvOS)
                .formStyle(.grouped)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(selected == nil || needsLogin ? "Done" : "Back") {
                            if selected == nil || needsLogin { dismiss() } else { select(nil) }
                        }.disabled(working != nil)
                    }
                }
            #endif
            #if os(iOS)
                .scrollDismissesKeyboard(.immediately)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle(selected?.rawValue ?? "Sources")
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
                Button("Refresh") { Task { await library.refresh(source) } }
                Button("Remove Source", role: .destructive) { confirmRemoval = true }
            }
        }
        Section(library.accounts[source] == nil ? "Connect" : "Replace connection") {
            Group {
                if source == .playlist {
                    SecureField("Playlist URL", text: $address)
                    SecureField("XMLTV URL (optional)", text: $guide)
                } else {
                    TextField("Server URL", text: $address)
                    TextField("Username", text: $username)
                    SecureField("Password", text: $password)
                    if source == .xtream { SecureField("XMLTV URL (optional)", text: $guide) }
                }
            }
            .autocorrectionDisabled()
            #if os(iOS) || os(tvOS)
                .textInputAutocapitalization(.never)
            #endif
            Toggle("Remember on this device", isOn: $remember)
            if source == .jellyfin && !remember {
                Text("Positions waiting to sync are kept only until you quit.").foregroundStyle(.secondary)
            }
            if address.lowercased().hasPrefix("http:") || guide.lowercased().hasPrefix("http:") {
                httpWarning
            }
            if let message { Text(message).foregroundStyle(.red).accessibilityLabel("Connection failed. " + message) }
            if working != nil {
                ProgressView("Connecting…")
                Button("Cancel") { working?.cancel() }
            } else {
                Button(library.accounts[source] == nil ? "Connect" : "Replace Source") { connect(source) }
                    .disabled(address.isEmpty || (source != .playlist && username.isEmpty))
            }
        }
        Text(
            source == .playlist
                ? "Paste the complete playlist address, including https://. A guide is optional."
                : "Enter the server address including https:// and any port or base path."
        )
        .font(.footnote).foregroundStyle(.secondary)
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
