import CryptoKit
import Foundation

/// Plex Home and device credentials live only for the pairing sheet's lifetime.
/// The account stores the access token supplied for the chosen server.
public struct PlexPairing: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> Data
    private let send: Send
    private let device = UUID()
    private let key = Curve25519.Signing.PrivateKey()
    private let keyID = UUID().uuidString
    private static let cloud = URL(string: "https://clients.plex.tv/api/v2/")!
    private static let home = URL(string: "https://plex.tv/api/")!

    public init() { send = Self.fetch }
    init(send: @escaping Send) { self.send = send }

    static func fetch(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await HTTP.session.data(for: request)
            try PlaybackIssue.check(response)
            try Task.checkCancellation()
            return data
        } catch let error as PlaybackIssue { throw error }
        catch {
            try Task.checkCancellation()
            throw PlaybackIssue.offline
        }
    }

    public struct Code: Sendable {
        fileprivate let id: Int
        fileprivate let device: UUID
        public let value: String
        public let expires: ContinuousClock.Instant
    }

    public struct Profile: Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let protected: Bool
        fileprivate let token: String
        fileprivate let device: UUID
        fileprivate let home: Bool
    }

    struct Link: Codable, Equatable, Sendable {
        let serverID: String
        let device: UUID
    }

    public struct Server: Identifiable, Sendable {
        public var id: String { link.serverID + ":" + url.absoluteString }
        public let url: URL
        public let name: String
        public let shared: Bool
        public let local: Bool
        public let relay: Bool
        let link: Link
        let token: String
        let user: String
        public let profile: String
    }

    static func request(_ url: URL, device: UUID, token: String? = nil) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Kater", forHTTPHeaderField: "X-Plex-Product")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
        request.setValue(version, forHTTPHeaderField: "X-Plex-Version")
        #if os(tvOS)
        let platform = "tvOS"
        #elseif os(iOS)
        let platform = "iOS"
        #else
        let platform = "macOS"
        #endif
        request.setValue(platform, forHTTPHeaderField: "X-Plex-Platform")
        request.setValue(device.uuidString, forHTTPHeaderField: "X-Plex-Client-Identifier")
        if let token {
            guard (1...16384).contains(token.utf8.count), token.utf8.allSatisfy({ (33...126).contains($0) })
            else { throw PlaybackIssue.rejected }
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }
        return request
    }

    private static func encoded(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    }

    private func proof() throws -> String {
        let now = Int(Date.now.timeIntervalSince1970)
        let header = try JSONSerialization.data(withJSONObject: ["alg": "EdDSA", "kid": keyID, "typ": "JWT"])
        let claims = try JSONSerialization.data(withJSONObject: [
            "aud": "plex.tv", "iss": device.uuidString, "iat": now, "exp": now + 120,
            "scope": "username,friendly_name,restricted",
        ])
        let input = Self.encoded(header) + "." + Self.encoded(claims)
        return try input + "." + Self.encoded(key.signature(for: Data(input.utf8)))
    }

    public func code() async throws -> Code {
        struct Reply: Decodable { let id: Int; let code: String; let expiresIn: Int? }
        var request = try Self.request(Self.cloud.appending(path: "pins"), device: device)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "strong": false, "jwk": ["kty": "OKP", "crv": "Ed25519", "alg": "EdDSA",
                                     "x": Self.encoded(key.publicKey.rawRepresentation), "kid": keyID],
        ])
        let reply = try JSONDecoder().decode(Reply.self, from: await send(request))
        guard reply.id > 0, reply.code.utf8.count == 4, Emby.validID(reply.code), (reply.expiresIn ?? 300) > 0
        else { throw PlaybackIssue.invalidData }
        return Code(id: reply.id, device: device, value: reply.code, expires: .now + .seconds(min(300, reply.expiresIn ?? 300)))
    }

    public func profiles(after code: Code) async throws -> [Profile]? {
        struct Grant: Decodable { let id: Int; let authToken: String? }
        struct User: Decodable { let id: Int; let username, friendlyName: String?; let home, protected: Bool? }
        guard code.device == device, code.expires > .now else { throw PlaybackIssue.missing }
        let url = try HTTP.query(Self.cloud.appending(path: "pins/\(code.id)"), ["deviceJWT": proof()])
        let reply = try JSONDecoder().decode(Grant.self, from: await send(Self.request(url, device: device)))
        guard reply.id == code.id else { throw PlaybackIssue.rejected }
        guard let token = reply.authToken, !token.isEmpty else { return nil }
        let info = try Self.request(Self.cloud.appending(path: "user"), device: device, token: token)
        let owner = try JSONDecoder().decode(User.self, from: await send(info))
        guard owner.id > 0 else { throw PlaybackIssue.rejected }
        if owner.home == true || owner.protected == true {
            var list = try Self.request(Self.home.appending(path: "v2/home/users"), device: device, token: token)
            list.setValue("application/xml", forHTTPHeaderField: "Accept")
            let attributes = try HomeXML.users(await send(list))
            var seen = Set<Int>()
            return try attributes.map { row in
                guard let id = row["id"].flatMap(Int.init), id > 0, seen.insert(id).inserted,
                    let name = MediaLanguage.first(row["title"], row["friendlyName"], row["username"])
                else { throw PlaybackIssue.invalidData }
                return Profile(id: id, name: name, protected: ["1", "true"].contains(row["protected"] ?? ""),
                               token: token, device: device, home: true)
            }
        }
        return [Profile(id: owner.id, name: MediaLanguage.first(owner.friendlyName, owner.username) ?? "Plex",
                        protected: false, token: token, device: device, home: false)]
    }

    public func servers(for profile: Profile, pin: String = "") async throws -> [Server] {
        guard profile.device == device else { throw PlaybackIssue.rejected }
        var token = profile.token
        if profile.home {
            var url = Self.home.appending(path: "home/users/\(profile.id)/switch")
            if profile.protected {
                guard pin.utf8.count == 4, pin.utf8.allSatisfy({ (48...57).contains($0) }) else { throw PlaybackIssue.rejected }
                url = try HTTP.query(url, ["pin": pin])
            }
            var request = try Self.request(url, device: device, token: token)
            request.httpMethod = "POST"
            request.setValue("application/xml", forHTTPHeaderField: "Accept")
            let rows = try HomeXML.users(await send(request))
            guard rows.count == 1, rows[0]["id"] == String(profile.id), let switched = rows[0]["authenticationToken"]
            else { throw PlaybackIssue.rejected }
            token = switched
        }
        struct Resource: Decodable {
            struct Route: Decodable { let uri: String; let local, relay: Bool? }
            let name, clientIdentifier, provides, accessToken: String?
            let owned: Bool?
            let connections: [Route]?
        }
        let url = try HTTP.query(Self.cloud.appending(path: "resources"),
                                 ["includeHttps": "1", "includeRelay": "1", "includeIPv6": "1"])
        let data = try await send(Self.request(url, device: device, token: token))
        let resources = try JSONDecoder().decode([Resource].self, from: data)
        var servers = [Server]()
        var seen = Set<String>()
        for resource in resources {
            guard resource.provides?.split(separator: ",").contains("server") == true,
                let id = resource.clientIdentifier, Emby.validID(id),
                let access = resource.accessToken, !access.isEmpty else { continue }
            for route in resource.connections ?? [] {
                guard let url = try? HTTP.address(route.uri), url.scheme?.lowercased() == "https",
                    url.query == nil, ["", "/"].contains(url.path) else { continue }
                let server = Server(url: url, name: resource.name ?? "Plex", shared: resource.owned != true,
                                    local: route.local == true, relay: route.relay == true,
                                    link: Link(serverID: id, device: device), token: access,
                                    user: String(profile.id), profile: profile.name)
                if seen.insert(server.id).inserted { servers.append(server) }
            }
        }
        guard !servers.isEmpty else { throw PlaybackIssue.rejected }
        return servers.sorted { $0.local && !$1.local }
    }

    public func login(_ server: Server, profile: UUID?, previous: Account? = nil) async throws -> Account {
        struct Identity: Decodable {
            struct Container: Decodable { let machineIdentifier: String }
            let MediaContainer: Container
        }
        guard server.link.device == device, server.url.scheme?.lowercased() == "https" else { throw PlaybackIssue.rejected }
        let identity = try Self.request(server.url.appending(path: "identity"), device: device)
        let data = try await send(identity)
        guard try JSONDecoder().decode(Identity.self, from: data).MediaContainer.machineIdentifier == server.link.serverID
        else { throw PlaybackIssue.rejected }
        var account = try Account(source: .plex, address: server.url.absoluteString, username: server.profile,
                                  secret: server.token, userID: server.user, id: previous?.scope.connectionID ?? UUID(),
                                  profileID: profile, name: previous?.name ?? "\(server.name) · \(server.profile)")
        account.plexLink = server.link
        if let previous, !account.canRenew(with: previous) { throw PlaybackIssue.rejected }
        return account
    }
}

private final class HomeXML: NSObject, XMLParserDelegate {
    private var rows = [[String: String]]()

    static func users(_ data: Data) throws -> [[String: String]] {
        guard data.count < 1_048_576 else { throw PlaybackIssue.invalidData }
        let collector = HomeXML()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = collector
        guard parser.parse(), !collector.rows.isEmpty else { throw PlaybackIssue.invalidData }
        return collector.rows
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName.lowercased() == "user" { rows.append(attributeDict) }
    }
}
