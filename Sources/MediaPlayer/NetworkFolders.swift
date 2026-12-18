import Foundation
import MediaCore
import SwiftUI

enum ShareKind: String, Identifiable {
    case smb = "SMB"
    case nfs = "NFS"
    var id: String { rawValue }
    var defaultPort: UInt16 { self == .smb ? 445 : 2049 }
    var service: String { self == .smb ? "_smb._tcp." : "_nfs._tcp." }
}

/// Discovery is opt-in and limited to Bonjour advertisements on the local network.
@MainActor @Observable
private final class ShareDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services = [NetService]()
    var found = [String: Endpoint]()
    var searching = false
    var error: String?
    struct Endpoint {
        let host: String
        let port: UInt16
    }

    func start(_ kind: ShareKind) {
        guard !searching else { return }
        browser.delegate = self
        searching = true
        error = nil
        browser.searchForServices(ofType: kind.service, inDomain: "local.")
    }

    func stop() {
        browser.stop()
        for service in services { service.stop() }
        services.removeAll()
        found.removeAll()
        searching = false
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard searching, services.count < 64 else { return }
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0 == service }
        found[service.name] = nil
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard searching, let host = sender.hostName, let port = UInt16(exactly: sender.port), port > 0 else { return }
        found[sender.name] = Endpoint(host: host.hasSuffix(".") ? String(host.dropLast()) : host, port: port)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        searching = false
        error = "Discovery unavailable. Check local network access or enter the host manually."
    }
}

/// Keep the field identity visible after a value replaces the prompt.
struct ConnectionField: View {
    private let title: LocalizedStringKey
    private let prompt: LocalizedStringKey?
    @Binding private var text: String
    @Environment(\.dynamicTypeSize) private var type

    init(_ title: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey? = nil) {
        self.title = title
        self._text = text
        self.prompt = prompt
    }

    var body: some View {
        let stack = type.isAccessibilitySize || prompt != nil
        let layout = stack ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title)
                .font(stack ? .subheadline : .body)
                .foregroundStyle(stack ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: prompt.map { Text($0) } ?? Text(verbatim: ""))
                .labelsHidden()
                .accessibilityLabel(title)
                .multilineTextAlignment(stack ? .leading : .trailing)
                .frame(maxWidth: .infinity)
        }
    }
}

struct NetworkFolderForm: View {
    let kind: ShareKind
    let previous: FileLibrary?
    let connect: (NetworkShare) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var discovery = ShareDiscovery()
    @State private var host = ""
    @State private var port = ""
    @State private var volume = ""
    @State private var mount = ""
    @State private var folder = ""
    @State private var username = ""
    @State private var domain = ""
    @State private var password = ""
    @State private var guest = false
    @State private var message: String?
    @State private var volumes = [String]()
    @State private var listing: Task<Void, Never>?

    private var canConnect: Bool {
        !host.isEmpty && !volume.isEmpty && (kind != .smb || guest || (!username.isEmpty && !password.isEmpty))
    }

    private var canSignIn: Bool {
        !host.isEmpty && UInt16(port) != nil && (guest || (!username.isEmpty && !password.isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                if previous == nil {
                    Section {
                        Button {
                            if discovery.searching { discovery.stop() } else { discovery.start(kind) }
                        } label: {
                            Label(discovery.searching ? "Stop Discovery" : "Find Nearby Servers",
                                  systemImage: discovery.searching ? "stop.circle" : "magnifyingglass")
                        }
                        if let error = discovery.error { Text(LocalizedStringKey(error)) }
                        if discovery.searching && discovery.found.isEmpty { Text("Searching the local network…") }
                        ForEach(discovery.found.keys.sorted(), id: \.self) { name in
                            if let endpoint = discovery.found[name] {
                                Button("\(name) · \(endpoint.host)") {
                                    host = endpoint.host
                                    port = String(endpoint.port)
                                    discovery.stop()
                                }
                            }
                        }
                    }
                }
                Section("Server") {
                    ConnectionField("Host", text: $host, prompt: "Host or IP address")
                    ConnectionField("Port", text: $port)
                        #if os(iOS)
                            .keyboardType(.numberPad)
                        #endif
                    if kind == .smb {
                        ConnectionField("Share name", text: $volume)
                        TextField("Subfolder (optional)", text: $folder)
                    } else {
                        ConnectionField("Export path", text: $volume, prompt: "Export path, e.g. /Media")
                        TextField("Mount port (automatic)", text: $mount)
                    }
                }.disabled(previous != nil)
                if kind == .smb {
                    Section("Sign in") {
                        Toggle("Guest", isOn: $guest).disabled(previous != nil)
                        if !guest {
                            ConnectionField("Username", text: $username).disabled(previous != nil)
                            TextField("Domain (optional)", text: $domain).disabled(previous != nil)
                            SecureField("Password", text: $password)
                        }
                    }
                    if previous == nil {
                        Section {
                            Button(listing == nil ? "List Shares" : "Loading Shares…") { loadVolumes() }
                                .disabled(!canSignIn || listing != nil)
                            ForEach(volumes, id: \.self) { name in
                                Button(name) { volume = name; folder = "" }
                            }
                        } footer: {
                            Text("Some servers hide their share list. A share name can always be entered manually.")
                        }
                    }
                }
                Section {
                    if let message { Text(LocalizedStringKey(message)).foregroundStyle(.secondary) }
                    #if os(tvOS)
                        Button("Connect") { submit() }.disabled(!canConnect)
                        Button("Cancel") { dismiss() }
                    #endif
                } footer: {
                    Text(kind == .nfs
                        ? "Use NFSv3 on a trusted network. Kater requests read-only access as an anonymous user. NFS traffic is unencrypted."
                        : "Confirm the server before entering a password. Kater reads this folder and saves access details with the encrypted index on this device. Guest access is for trusted networks only.")
                }
            }
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            #if !os(tvOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle(kind.rawValue)
            #if !os(tvOS)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Connect") { submit() }.disabled(!canConnect)
                    }
                }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 470, minHeight: 540)
        #endif
        .onAppear {
            switch previous?.share {
            case .smb(let s):
                host = s.host; port = String(s.port); volume = s.share; folder = s.folder
                username = s.username ?? ""; domain = s.domain; guest = s.username == nil
            case .nfs(let s):
                host = s.host; port = String(s.port); volume = s.exportPath; mount = s.mountPort.map(String.init) ?? ""
            case nil: port = String(kind.defaultPort)
            }
        }
        .onChange(of: [host, port, username, domain, password, String(guest)]) {
            listing?.cancel()
            listing = nil
            volumes.removeAll()
            message = nil
        }
        .onDisappear { listing?.cancel(); discovery.stop(); password = "" }
    }

    private func loadVolumes() {
        guard let port = UInt16(port), listing == nil else { return }
        volumes.removeAll()
        message = nil
        listing = Task {
            defer { if !Task.isCancelled { listing = nil } }
            do {
                let names = try await SMBShare.volumes(host: host, port: port, username: guest ? nil : username,
                    password: guest ? nil : password, domain: guest ? "" : domain)
                try Task.checkCancellation()
                volumes = names
                if names.isEmpty { message = "No visible shares. Enter a share name manually." }
            } catch {
                if !Task.isCancelled { message = "Couldn’t list shares. Check the account or enter a share name." }
            }
        }
    }

    private func submit() {
        do {
            guard let port = UInt16(port) else { throw PlaybackIssue.invalidAddress }
            switch kind {
            case .smb:
                let path = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                connect(.smb(try SMBShare(host: host, port: port, share: volume, folder: path,
                    username: guest ? nil : username, password: guest ? nil : password, domain: guest ? "" : domain)))
            case .nfs:
                guard mount.isEmpty || UInt16(mount) != nil else { throw PlaybackIssue.invalidAddress }
                connect(.nfs(try NFSShare(host: host, exportPath: volume, port: port, mountPort: UInt16(mount))))
            }
            dismiss()
        } catch { message = "Check the host, ports and folder path." }
    }
}
