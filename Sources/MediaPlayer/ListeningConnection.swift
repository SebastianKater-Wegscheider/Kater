// SPDX-License-Identifier: MPL-2.0
#if os(iOS)
import MediaCore
import SwiftUI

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
                                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        }
                        LabeledContent("Audiobooks", value: books.count.formatted())
                            .font(.headline)
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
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
                    Text("Hiding audiobooks stops playback. Your sign-in and listening positions stay on this iPhone.")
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
        }
        .navigationTitle("Audiobookshelf")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(saving)
        .toolbar {
            if standalone {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: finish)
                        .disabled(saving)
                        .accessibilityIdentifier("listening.close")
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .navigationBarBackButtonHidden(saving)
        .overlay { if saving { ProgressView() } }
        .onDisappear { if !saving { discard() } }
    }

    private var login: some View {
        Group {
            Section {
                TextField("Server URL", text: $address)
                    .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($focused, equals: .server)
                    .submitLabel(.next).onSubmit { focused = .name }
                    .disabled(renewing).accessibilityIdentifier("listening.address")
                TextField("Username", text: $username)
                    .textContentType(.username).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($focused, equals: .name)
                    .submitLabel(.next).onSubmit { focused = .password }
                    .accessibilityIdentifier("listening.username")
                SecureField("Password", text: $password)
                    .textContentType(.password).focused($focused, equals: .password)
                    .submitLabel(.go).onSubmit(connect)
                    .accessibilityIdentifier("listening.password")
            } footer: {
                Text("This server receives your sign-in, a device identifier and listening positions. Kater saves the session in Keychain.")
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
#endif
