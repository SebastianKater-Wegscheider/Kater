// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import MediaCore
import SwiftUI

struct RequestTarget: Identifiable, Hashable {
    let service: RequestService
    let profile: UUID
    let id: UUID
    let name: String
    var key: String { service == .books ? "books" : "seerr" }
    var symbol: String { service == .books ? "headphones" : "film" }
}

extension Library {
    func readRequestPairs() async throws {
        let expected = requestTargets
        let vault = requestVault
        var loaded = [UUID: RequestPair]()
        for target in expected {
            loaded[target.id] = try await vault.requestPair(library: target.id, profile: target.profile)
        }
        try Task.checkCancellation()
        if expected == requestTargets && vault === requestVault { requestPairs = loaded }
    }

    var requestTargets: [RequestTarget] {
        guard restored, !switching, !selectingProfile else { return [] }
        var result = visible(.jellyfin).filter { !isTemporary($0.id) }.map {
            RequestTarget(service: .seerr, profile: profile.id, id: $0.id,
                          name: $0.name ?? $0.address.host() ?? "Jellyfin")
        }
        if hasListening, let book = listening.connection {
            result.append(RequestTarget(service: .books, profile: profile.id, id: book.connection,
                                        name: URL(string: book.address)?.host() ?? "Audiobookshelf"))
        }
        return result
    }
}

extension RequestFailure {
    var message: LocalizedStringKey {
        switch self {
        case .address: "Use an HTTPS address without credentials or a query."
        case .expired: "Sign in again to check your requests."
        case .forbidden: "This account cannot make that request."
        case .quota: "You’ve reached the request limit for this account."
        case .duplicate: "Already available or requested. Check your library and requests."
        case .changed: "The selection has changed. Check again."
        case .missing: "This item is no longer available."
        case .uncertain: "The server may have received this request. Check the status before trying again."
        case .invalid: "Check the service address, account and supported version."
        case .unavailable: "Couldn’t reach the request service. Try again."
        }
    }

    static func problem(_ error: Error) -> RequestFailure { error as? RequestFailure ?? .unavailable }
}

/// Reading the local directory never contacts a service. Choosing an external
/// search explicitly is the only way to transmit a query.
struct RequestLinks: View {
    @Environment(Library.self) private var library
    var search: String?
    var booksOnly = false
    var videoOnly = false
    var connection: UUID?
    var revealVideo: (() -> Void)?
    @State private var failure: RequestFailure?
    @State private var removing: RequestPair?
    @State private var failedToRemove = false

    private var targets: [RequestTarget] {
        library.requestTargets.filter { target in
            (!booksOnly || target.service == .books) && (!videoOnly || target.service == .seerr)
                && (connection == nil || connection == target.id)
        }
    }

    var body: some View {
        Group {
            if search == nil {
                if let failure { Text(failure.message).foregroundStyle(.secondary) }
                if failedToRemove { Text("Couldn’t remove the connection.") }
            }
            ForEach(targets) { target in
                if let pair = library.requestPairs[target.id], pair.profile == target.profile, pair.service == target.service {
                    NavigationLink {
                        RequestSearchPage(target: target, pair: pair, seed: search ?? "", revealVideo: revealVideo)
                            .id(pair.id)
                    } label: {
                        if search != nil {
                            if target.service == .books { Label("Search ReadMeABook", systemImage: "headphones") }
                            else { Label("Search Seerr", systemImage: "film") }
                        } else {
                            label(target, pair.name)
                        }
                    }
                    .accessibilityIdentifier("request.connect." + target.key)
                    if search == nil {
                        NavigationLink {
                            RequestLoginView(target: target, current: pair) { library.requestPairs[target.id] = $0 }
                        } label: {
                            Label("Sign In Again", systemImage: "person.crop.circle")
                        }
                        Button(role: .destructive) { removing = pair } label: {
                            Label("Remove Connection", systemImage: "minus.circle")
                        }
                    }
                } else if search == nil {
                    NavigationLink {
                        RequestLoginView(target: target, current: nil) { library.requestPairs[target.id] = $0 }
                    } label: { label(target, nil) }
                    .accessibilityIdentifier("request.connect." + target.key)
                }
            }
        }
        .task(id: targets) {
            guard search == nil else { return }
            failure = nil
            do { try await library.readRequestPairs() }
            catch { if !Task.isCancelled { failure = .problem(error) } }
        }
        .alert("Remove Connection?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { pair in
            Button("Remove Connection", role: .destructive) {
                Task {
                    do {
                        try await library.requestVault.disconnectRequests(pair)
                        library.requestPairs[pair.library] = nil
                        failedToRemove = false
                    } catch { failedToRemove = true }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { pair in
            Text("Removing this connection won’t cancel requests on the server or change your playback library.")
        }
    }

    private func label(_ target: RequestTarget, _ owner: String?) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: target.service.rawValue)
                Text(verbatim: [owner, target.name].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary).font(.callout)
            }
        } icon: { Image(systemName: target.symbol) }
    }
}

struct RequestDirectory: View {
    let revealVideo: () -> Void

    var body: some View {
        List {
            Section {
                RequestLinks(revealVideo: revealVideo)
            } footer: {
                Text("Choose a separate account for requests. Your library credentials stay with your playback server.")
            }
        }
        .navigationTitle("Request Services")
    }
}

private struct RequestLoginView: View {
    let target: RequestTarget
    let current: RequestPair?
    let connected: (RequestPair) -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var username = ""
    @State private var secret = ""
    @State private var validated: PersonalCatalogue.SignIn?
    @State private var failure: RequestFailure?
    @State private var loading = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        Form {
            if library.requestTargets.contains(target) {
                Section {
                    LabeledContent("Library") { Text(verbatim: target.name) }
                    if let validated {
                        LabeledContent("Account") { Text(verbatim: validated.pair.name) }
                        Text(verbatim: validated.pair.root.absoluteString).foregroundStyle(.secondary)
                    } else {
                        TextField("Server", text: $address, prompt: Text(verbatim: "https://example.test"))
                            .accessibilityIdentifier("request.server")
                            #if os(iOS) || os(tvOS)
                            .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                            #endif
                        if target.service == .seerr {
                            TextField("Seerr account email", text: $username)
                                .accessibilityIdentifier("request.username")
                                #if os(iOS) || os(tvOS)
                                .textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled()
                                #endif
                            SecureField("Password", text: $secret).accessibilityIdentifier("request.secret")
                        } else {
                            SecureField("Personal API token", text: $secret).accessibilityIdentifier("request.secret")
                        }
                    }
                } footer: {
                    if target.service == .books {
                        Text("Use your ReadMeABook token. Only searches you choose are sent to ReadMeABook.")
                    } else {
                        Text("Use a local Seerr account. Only searches you choose are sent to Seerr.")
                    }
                }
                if let failure { Text(failure.message).foregroundStyle(.secondary) }
                if loading {
                    ProgressView()
                    Button("Cancel", role: .cancel) { task?.cancel(); loading = false }
                } else if let validated {
                    Button("Connect") { save(validated) }.accessibilityIdentifier("request.save")
                    Button("Cancel", role: .cancel) { self.validated = nil }
                } else {
                    Button("Sign In") { signIn() }.accessibilityIdentifier("request.validate")
                        .disabled(address.isEmpty || secret.isEmpty || (target.service == .seerr && username.isEmpty))
                }
            } else {
                Text("This connection is no longer available.")
            }
        }
        .navigationTitle(Text(verbatim: target.service.rawValue))
        .onAppear { if let current { address = current.root.absoluteString } }
        .onDisappear { task?.cancel(); secret = "" }
    }

    private func signIn() {
        failure = nil
        loading = true
        task = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                let value = try await PersonalCatalogue.signIn(service: target.service, address: address, username: username,
                                                              secret: secret, profile: target.profile, library: target.id)
                guard !Task.isCancelled, library.requestTargets.contains(target) else { return }
                secret = ""
                validated = value
            } catch { if !Task.isCancelled { failure = .problem(error) } }
        }
    }

    private func save(_ login: PersonalCatalogue.SignIn) {
        guard library.requestTargets.contains(target) else { return }
        loading = true
        task = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                try await library.requestVault.saveRequestLogin(login, replacing: current, profile: target.profile)
                guard !Task.isCancelled, library.requestTargets.contains(target) else { return }
                connected(login.pair)
                dismiss()
            } catch { if !Task.isCancelled { failure = .problem(error) } }
        }
    }
}
#endif
