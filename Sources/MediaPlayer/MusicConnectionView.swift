// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

extension MusicService {
    var title: String { self == .droppedNeedle ? "DroppedNeedle" : "Navidrome" }
}

extension MusicLibraryError {
    var explanation: LocalizedStringKey {
        switch self {
        case .invalidRequest: "Enter an HTTPS server address and check the sign-in fields."
        case .musicAppsDisabled: "OpenSubsonic is off. Ask the server administrator to enable it in DroppedNeedle settings, then save again."
        case .invalidResponse: "Check the server address and enable access for music apps."
        case .reauthenticate: "Check your music credentials and sign in again."
        case .forbidden: "This account cannot access this music."
        case .missing: "The music server could not find this item."
        case .rateLimited: "The music server is busy. Try again later."
        case .incompatible: "This server or audio format is not supported."
        case .offline, .timeout: "The music server is offline. Check the connection and try again."
        case .server: "The music server could not complete this action."
        }
    }
}

struct MusicSourceButton: View {
    @State private var showing = false
    @Environment(\.locale) private var locale

    var body: some View {
        Button("Music", systemImage: "music.note") { showing = true }
            .accessibilityIdentifier("music.connect")
            #if os(tvOS)
                .fullScreenCover(isPresented: $showing) {
                    sources
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.ignoresSafeArea())
                        .preferredColorScheme(.dark)
                }
            #else
                .sheet(isPresented: $showing) { sources }
            #endif
    }

    var sources: some View {
        NavigationStack {
            List { Section("Music") { MusicSourceLinks { showing = false } } }
                .navigationTitle("Music")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showing = false } } }
        }
        .environment(\.locale, locale)
        #if os(macOS)
            .frame(width: 520, height: 560)
        #endif
    }
}

struct MusicSourceLinks: View {
    @Environment(Library.self) private var library
    let finish: () -> Void
    var body: some View {
        ForEach(library.music.accounts.connections) { account in
            NavigationLink {
                MusicEditor(service: account.service, account: account, finish: finish)
            } label: {
                Label { Text(verbatim: account.name) } icon: { Image(systemName: "music.note.list") }
            }
        }
        ForEach(MusicService.allCases) { service in
            NavigationLink {
                MusicEditor(service: service, account: nil, finish: finish)
            } label: {
                Label { Text(verbatim: service.title) } icon: { Image(systemName: "plus.circle") }
            }
            .accessibilityIdentifier("music.add." + service.rawValue)
        }
    }
}

struct MusicEditor: View {
    let service: MusicService
    let account: MusicConnection?
    let finish: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var username = ""
    @State private var secret = ""
    @State private var useKey = false
    @State private var name = ""
    @State private var working: Task<Void, Never>?
    @State private var failure: LocalizedStringKey?
    @State private var removing = false
    @State private var initialized = false

    var body: some View {
        Form {
            if let failure { Section { Text(failure).foregroundStyle(.secondary) } }
            if working != nil {
                Section {
                    ProgressView("Checking library…")
                    Button("Cancel") { cancel() }
                }
            } else {
                Section {
                    TextField("Server address", text: $address, prompt: Text(verbatim: "https://music.example"))
                        #if !os(macOS)
                            .keyboardType(.URL)
                        #endif
                        .accessibilityIdentifier("music.server")
                    TextField("Name (optional)", text: $name)
                    if service == .navidrome {
                        Toggle("Use a player API key", isOn: $useKey)
                            .accessibilityIdentifier("music.useKey")
                            .onChange(of: useKey) { secret = "" }
                    }
                    if !useKey {
                        TextField("Username", text: $username).accessibilityIdentifier("music.username")
                    }
                    SecureField(useKey ? "API key" : service == .droppedNeedle ? "App password" : "Password", text: $secret)
                        .accessibilityIdentifier("music.password")
                } footer: {
                    if service == .droppedNeedle {
                        Text("Enable access for music apps in DroppedNeedle and create an app password for this device.")
                    } else {
                        Text("Use a player API key if supported by your Navidrome server. Otherwise sign in with your username and password.")
                    }
                }
                Section {
                    Button("Save") { submit(removal: false) }
                        .disabled(address.isEmpty || secret.isEmpty || (!useKey && username.isEmpty))
                        .accessibilityIdentifier("music.save")
                } footer: {
                    Text("This server receives your library searches and playback requests.")
                }
                if account != nil {
                    Section {
                        Button("Remove Music Source", role: .destructive) { removing = true }
                    }
                }
            }
        }
        #if !os(macOS)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
        #endif
        #if os(tvOS)
            .frame(maxWidth: 1200)
        #endif
        .navigationTitle(Text(verbatim: service.title))
        .onAppear {
            guard !initialized else { return }
            initialized = true
            address = account?.address ?? ""
            name = account?.name ?? ""
            username = account?.username ?? ""
            useKey = account?.usesAPIKey ?? false
        }
        .onDisappear { cancel(); secret = "" }
        .confirmationDialog("Remove Music Source", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { submit(removal: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the connection, its saved music and its queue from this profile. Files on the server stay unchanged.")
        }
    }

    private func cancel() {
        working?.cancel()
        working = nil
    }

    private func submit(removal: Bool) {
        guard working == nil else { return }
        let music = library.music
        let accounts = music.accounts
        failure = nil
        working = Task {
            do {
                if removal, let account {
                    try await accounts.remove(account.id)
                } else {
                    if useKey {
                        let supported = try await OpenSubsonic.supportsAPIKey(address: address, service: service)
                        guard supported else { throw MusicLibraryError.incompatible }
                    }
                    try Task.checkCancellation()
                    let credential: MusicCredential = useKey ? .apiKey(secret) : .password(username: username, password: secret)
                    try await accounts.save(service: service, address: address, credential: credential,
                                            name: name, replacing: account?.id)
                }
                music.accountsChanged()
                guard !Task.isCancelled else { return }
                working = nil
                secret = ""
                finish()
            } catch {
                guard !Task.isCancelled else { return }
                working = nil
                if let issue = error as? MusicLibraryError { failure = issue.explanation }
                else if let problem = error as? PlaybackIssue { failure = LocalizedStringKey(problem.localizedDescription) }
                else { failure = MusicLibraryError.server.explanation }
            }
        }
    }
}

/// Only the secret can change. General account edits continue to use MusicEditor.
struct MusicRenewal: View {
    let account: MusicConnection
    let finish: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var secret = ""
    @State private var operation: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var failure: LocalizedStringKey?
    @State private var confirmKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: account.name).font(.headline)
                        Text(verbatim: account.address).foregroundStyle(.secondary)
                        if let username = account.username { Text(verbatim: username) }
                    }
                }
                if let failure { Section { Text(failure).accessibilityIdentifier("music.renewFailure") } }
                if operation != nil {
                    Section {
                        ProgressView("Checking library…")
                        Button("Cancel") { cancel() }
                    }
                } else {
                    Section {
                        SecureField(account.usesAPIKey ? "API key" : account.service == .droppedNeedle
                            ? "App password" : "Password", text: $secret)
                            .accessibilityIdentifier("music.renewSecret")
                            #if !os(macOS)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            #endif
                    } footer: {
                        if account.usesAPIKey {
                            Text("A new API key may belong to another account. Replacing it clears this library’s saved items and queue.")
                        } else if account.service == .droppedNeedle {
                            Text("Enable access for music apps in DroppedNeedle and create an app password for this device.")
                        }
                    }
                    Section {
                        Button("Sign In Again") {
                            if account.usesAPIKey { confirmKey = true } else { submit() }
                        }
                        .disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("music.renewSubmit")
                    }
                }
            }
            .navigationTitle("Sign In Again")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel(); dismiss() }
                        .accessibilityIdentifier("music.renewCancel")
                }
            }
            .alert("Replace this API key?", isPresented: $confirmKey) {
                Button("Replace Key", role: .destructive) { submit() }
                    .accessibilityIdentifier("music.replaceKey")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This clears the saved items and queue for this library on this profile.")
            }
            #if os(tvOS)
            .frame(maxWidth: 1050)
            .onExitCommand { cancel(); dismiss() }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 450, minHeight: 470)
        #elseif os(tvOS)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        #endif
        .onDisappear { cancel(); secret = "" }
    }

    private func cancel() {
        generation = UUID()
        operation?.cancel()
        operation = nil
    }

    private func submit() {
        guard operation == nil else { return }
        let current = UUID()
        generation = current
        failure = nil
        let music = library.music
        operation = Task {
            defer { if generation == current { operation = nil } }
            do {
                try await music.accounts.renew(account, secret: secret)
                music.renewed(account)
                if !Task.isCancelled, generation == current { secret = ""; finish() }
            } catch {
                guard !Task.isCancelled, generation == current else { return }
                if let issue = error as? MusicLibraryError { failure = issue.explanation }
                else if let problem = error as? PlaybackIssue { failure = LocalizedStringKey(problem.localizedDescription) }
                else { failure = MusicLibraryError.server.explanation }
                secret = ""
            }
        }
    }
}
