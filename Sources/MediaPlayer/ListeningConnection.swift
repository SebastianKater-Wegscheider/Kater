// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct ListeningSourceLabel: View {
    let audio: Listening

    var body: some View {
        if audio.connection != nil && !audio.enabled {
            SourceStatusLine(status: "Hidden", color: .secondary) { Text("Audiobookshelf") }
        } else if audio.refreshing {
            SourceStatusLine(status: "Checking", color: .secondary, checking: true) { Text("Audiobookshelf") }
        } else if let issue = audio.catalogueIssue {
            let status: LocalizedStringKey = switch issue {
            case .rejected: "Sign in"
            case .offline: "Offline"
            default: "Check"
            }
            SourceStatusLine(status: status, color: .orange) { Text("Audiobookshelf") }
        } else if audio.enabled {
            // A saved catalogue can be available before the first network refresh.
            SourceStatusLine(status: "Active", color: .green) { Text("Audiobookshelf") }
        } else {
            Label("Audiobookshelf", systemImage: "headphones")
        }
    }
}

/// Also available before a video source or a navigation stack exists.
struct ListeningSourceButton: View {
    var identifier = "listening.source"
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    @State private var presenting = false

    var body: some View {
        Button { presenting = true } label: {
            #if os(tvOS)
                HStack(spacing: 20) {
                    if library.listening.connection == nil && library.listening.catalogueIssue == nil {
                        Text("Audiobookshelf").font(.headline.weight(.semibold))
                        Spacer(minLength: 0)
                        Text("Server address").foregroundStyle(.primary.opacity(0.74))
                    } else {
                        ListeningSourceLabel(audio: library.listening)
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                }.frame(minHeight: 58)
            #else
                ListeningSourceLabel(audio: library.listening)
            #endif
        }
        .accessibilityIdentifier(identifier)
        #if os(tvOS)
            .fullScreenCover(isPresented: $presenting) {
                connection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.ignoresSafeArea())
                    .preferredColorScheme(.dark)
            }
        #else
            .sheet(isPresented: $presenting) { connection }
        #endif
    }

    private var connection: some View {
        NavigationStack {
            ListeningConnection(audio: library.listening, standalone: true) { presenting = false }
                #if os(tvOS)
                    .frame(maxWidth: 1120)
                #endif
        }
        .environment(\.locale, locale)
        #if os(macOS)
            .frame(width: 520, height: 570)
        #endif
    }
}

struct ListeningConnection: View {
    let audio: Listening
    var standalone = false
    let finish: () -> Void
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var issue: PlaybackIssue?
    @State private var candidate: Audiobookshelf?
    @State private var books: [Audiobook] = []
    @State private var checking: Task<Void, Never>?
    @State private var saving = false
    @State private var renewing = false
    @State private var warn = false
    @State private var remove = false
    @FocusState private var focused: Field?
    private enum Field { case server, name, password }

    var body: some View {
        Form {
            if let issue = issue ?? audio.catalogueIssue {
                Section { Text(LocalizedStringKey(issue.localizedDescription)).foregroundStyle(.secondary) }
            }
            if checking != nil {
                Section {
                    ProgressView("Checking library…")
                    Button("Cancel") { discard() }
                }
            } else if let candidate {
                Section {
                    if books.isEmpty {
                        ContentUnavailableView("No audiobooks found", systemImage: "headphones",
                            description: Text("Check the library and your access on the server."))
                    } else {
                        if let book = books.first(where: \.hasCover) {
                            BookCover(audio: audio, book: book, size: 158, preview: candidate)
                                .frame(maxWidth: .infinity).padding(.bottom)
                                .listRowBackground(Color.clear)
                            #if os(iOS)
                                .listRowSeparator(.hidden)
                            #endif
                        }
                        LabeledContent("Audiobooks", value: books.count.formatted())
                            .font(.headline)
                            .listRowBackground(Color.clear)
                            #if os(iOS)
                                .listRowSeparator(.hidden)
                            #endif
                        Button {
                            perform {
                                try await audio.connect(candidate, catalogue: books)
                                self.candidate = nil
                                finish()
                            }
                        } label: {
                            Text(renewing ? "Save" : "Show Audiobooks").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                        .accessibilityIdentifier("listening.enable")
                    }
                    Button("Cancel") { discard() }
                        .frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
            } else if let saved = audio.connection, !renewing {
                Section {
                    Toggle("Show Audiobooks", isOn: Binding(get: { audio.enabled }, set: { active in
                        perform { try await audio.setVisible(active) }
                    })).accessibilityIdentifier("listening.visibility")
                } footer: {
                    Text("Hiding audiobooks stops playback. Your sign-in and listening positions stay on this device.")
                }
                Section {
                    LabeledContent("Server", value: saved.address)
                    LabeledContent("Username", value: saved.username)
                    if audio.enabled {
                        Button("Refresh") { perform { await audio.refresh(force: true) } }
                    }
                    Button("Sign In Again") {
                        address = saved.address
                        username = saved.username
                        renewing = true
                    }
                }
                Section {
                    Button("Remove Source", role: .destructive) { remove = true }
                        .accessibilityIdentifier("listening.remove")
                        .confirmationDialog("Remove Audiobookshelf?", isPresented: $remove, titleVisibility: .visible) {
                            Button("Remove Source", role: .destructive) {
                                perform { try await audio.remove(); finish() }
                            }.accessibilityIdentifier("listening.confirmRemoval")
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("The sign-in and local listening positions will be deleted. Unsynced progress will be lost. Books stay on the server.")
                        }
                }
            } else {
                login
            }
            #if os(tvOS)
                if standalone {
                    Button("Back", action: finish).accessibilityIdentifier("listening.close")
                }
            #endif
        }
        .sourceTitle("Audiobookshelf", prominent: standalone && audio.connection == nil)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #elseif os(macOS)
            .formStyle(.grouped)
        #endif
        .disabled(saving)
        #if !os(tvOS)
            .toolbar {
                if standalone {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", action: finish)
                            .disabled(saving)
                            .accessibilityIdentifier("listening.close")
                    }
                }
            }
        #endif
        .interactiveDismissDisabled(saving)
        .navigationBarBackButtonHidden(saving)
        .overlay { if saving { ProgressView() } }
        .onDisappear { if !saving { discard() } }
    }

    private var login: some View {
        Group {
            Section {
                TextField("Server URL", text: $address)
                    #if !os(macOS)
                        .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled().focused($focused, equals: .server)
                    #if os(iOS)
                        .submitLabel(.next)
                    #endif
                    .onSubmit { focused = .name }
                    .disabled(renewing).accessibilityIdentifier("listening.address")
                TextField("Username", text: $username)
                    .textContentType(.username)
                    #if !os(macOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled().focused($focused, equals: .name)
                    #if os(iOS)
                        .submitLabel(.next)
                    #endif
                    .onSubmit { focused = .password }
                    .accessibilityIdentifier("listening.username")
                SecureField("Password", text: $password)
                    .textContentType(.password).focused($focused, equals: .password)
                    #if os(iOS)
                        .submitLabel(.go)
                    #endif
                    .onSubmit(connect)
                    .accessibilityIdentifier("listening.password")
            } footer: {
                Text("This server receives your sign-in, a device identifier and listening positions. Kater saves the session in Keychain.")
                    #if os(tvOS)
                        .foregroundStyle(standalone && audio.connection == nil ? Color.white.opacity(0.90) : Color.secondary)
                    #endif
            }
            Section {
                Button(action: connect) {
                    Text(issue == nil ? "Connect" : "Try Again").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                .disabled(username.isEmpty || address.isEmpty)
                .accessibilityIdentifier("listening.connect")
                .confirmationDialog("Use an unencrypted connection?", isPresented: $warn, titleVisibility: .visible) {
                    Button("Connect over HTTP", role: .destructive) { check() }
                        .accessibilityIdentifier("listening.http")
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Others on the network may read your password and listening activity. Use HTTPS whenever possible.")
                }
                if renewing { Button("Cancel") { renewing = false; discard() } }
            }
        }
    }

    private func connect() {
        focused = nil
        guard !username.isEmpty, !address.isEmpty else { return }
        do {
            if try Audiobookshelf.address(address).scheme?.lowercased() == "http" { warn = true }
            else { check() }
        } catch { issue = .invalidAddress }
    }

    private func check() {
        issue = nil
        checking = Task {
            var pending: Audiobookshelf?
            do {
                let client = try await Audiobookshelf.login(address: address, username: username, password: password)
                pending = client
                try Task.checkCancellation()
                let result = try await client.catalogue()
                try Task.checkCancellation()
                password = ""
                books = result
                candidate = client
            } catch {
                if let pending { Task { await pending.logout() } }
                if !Task.isCancelled { issue = error as? PlaybackIssue ?? .invalidData }
            }
            if !Task.isCancelled { checking = nil }
        }
    }

    private func discard() {
        checking?.cancel()
        checking = nil
        if let candidate { Task { await candidate.logout() } }
        candidate = nil
        books = []
        password = ""
        issue = nil
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        saving = true
        issue = nil
        Task {
            defer { saving = false }
            do { try await action() }
            catch { issue = error as? PlaybackIssue ?? .keychain }
        }
    }
}
