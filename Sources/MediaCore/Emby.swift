import Foundation

/// The two servers share the MediaBrowser item and playback model. Keep the
/// server-specific authentication and user resources at the HTTP boundary.
enum Emby {
    static func resource(_ path: String, userID: String) throws -> String {
        if path == "Users/AuthenticateByName" { return path }
        guard validID(userID) else { throw PlaybackIssue.rejected }
        let base = "Users/\(userID)"
        switch path {
        case "UserViews": return base + "/Views"
        case "UserItems/Resume": return base + "/Items/Resume"
        case "Items": return base + "/Items"
        default:
            for (resource, name) in [("UserPlayedItems/", "PlayedItems"), ("UserFavoriteItems/", "FavoriteItems")]
            where path.hasPrefix(resource) {
                let id = String(path.dropFirst(resource.count))
                guard validID(id) else { throw PlaybackIssue.invalidData }
                return base + "/" + name + "/" + id
            }
            return path
        }
    }

    static func validID(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    struct UserItem: Decodable {
        let Id: String
        let UserData: WatchState
    }
}

public struct EmbyConnect: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> Data
    private let send: Send
    private let device: UUID
    private let base = URL(string: "https://connect.emby.media/service/")!

    public init() {
        self.init { request in
            do {
                let (data, response) = try await HTTP.session.data(for: request)
                try PlaybackIssue.check(response)
                guard data.count <= 1_048_576 else { throw PlaybackIssue.invalidData }
                return data
            } catch is CancellationError { throw CancellationError() } catch {
                throw error as? PlaybackIssue ?? PlaybackIssue.offline
            }
        }
    }

    init(device: UUID = UUID(), send: @escaping Send) {
        self.device = device
        self.send = send
    }

    // Only the selected server's exchange key is saved with the Keychain entry.
    // The global Connect token and unselected grants stay in memory.
    struct Link: Sendable, Codable, Equatable {
        let user: String
        let server: String
        let access: String
    }

    public struct Server: Identifiable, Sendable {
        public let name: String
        public let url: URL
        public var id: String { link.server + "/" + url.absoluteString }
        fileprivate let link: Link
    }

    private func cloud(_ path: String, parameters: [String: String], post: Bool, token: String? = nil) async throws -> Data {
        try Task.checkCancellation()
        let url = base.appending(path: path)
        var request = URLRequest(url: post ? url : try HTTP.query(url, parameters))
        request.setValue("Kater/0.1.0", forHTTPHeaderField: "X-Application")
        if let token { request.setValue(token, forHTTPHeaderField: "X-Connect-UserToken") }
        if post {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let encoded = try HTTP.query(url, parameters).query(percentEncoded: true)
            request.httpBody = Data((encoded ?? "").utf8)
        }
        let response = try await send(request)
        try Task.checkCancellation()
        return response
    }

    private struct Pin: Decodable {
        let DeviceId: String?
        let Pin: String?
        let IsConfirmed: Bool?
    }

    public func requestCode() async throws -> String {
        let data = try await cloud("pin", parameters: ["deviceId": device.uuidString], post: true)
        let reply = try JSONDecoder().decode(Pin.self, from: data)
        guard reply.DeviceId == nil || reply.DeviceId == device.uuidString,
            let code = reply.Pin, (4...12).contains(code.count), Emby.validID(code) else { throw PlaybackIssue.invalidData }
        return code
    }

    public func servers(after code: String) async throws -> [Server]? {
        struct Auth: Decodable { let AccessToken, UserId: String }
        struct Grant: Decodable {
            let AccessKey, SystemId, Name: String?
            let Url, LocalAddress: String?
        }
        guard (4...12).contains(code.count), Emby.validID(code) else { throw PlaybackIssue.rejected }
        let pair = ["deviceId": device.uuidString, "pin": code]
        let data = try await cloud("pin", parameters: pair, post: false)
        let reply = try JSONDecoder().decode(Pin.self, from: data)
        guard reply.DeviceId == nil || reply.DeviceId == device.uuidString,
            reply.Pin == nil || reply.Pin == code else { throw PlaybackIssue.rejected }
        guard reply.IsConfirmed == true else { return nil }
        let exchange = try await cloud("pin/authenticate", parameters: pair, post: true)
        let auth = try JSONDecoder().decode(Auth.self, from: exchange)
        guard Emby.validID(auth.UserId), Self.validToken(auth.AccessToken) else { throw PlaybackIssue.rejected }
        let list = try await cloud("servers", parameters: ["userId": auth.UserId], post: false, token: auth.AccessToken)
        let records = try JSONDecoder().decode([Grant].self, from: list)
        var seen = Set<String>()
        var servers: [Server] = []
        for record in records {
            guard let access = record.AccessKey, Self.validToken(access), let id = record.SystemId, Emby.validID(id)
            else { continue }
            let link = Link(user: auth.UserId, server: id, access: access)
            for raw in [record.LocalAddress, record.Url].compactMap({ $0 }) {
                guard let url = try? HTTP.address(raw), url.scheme?.lowercased() == "https", url.query == nil else { continue }
                let server = Server(name: record.Name ?? url.host() ?? "Emby", url: url, link: link)
                if seen.insert(server.id).inserted { servers.append(server) }
            }
        }
        return servers
    }

    private static func validToken(_ token: String) -> Bool {
        (1...2048).contains(token.utf8.count) && token.utf8.allSatisfy { (33...126).contains($0) }
    }

    public func login(_ server: Server, profile: UUID?, previous: Account? = nil) async throws -> Account {
        let input = try Account(source: .emby, address: server.url.absoluteString,
            id: previous?.scope.connectionID ?? UUID(), profileID: profile, name: previous?.name ?? server.name)
        if let previous {
            guard previous.source == .emby, input.address == previous.address, input.id == previous.id,
                previous.embyLink == nil || previous.embyLink?.server == server.link.server
            else { throw PlaybackIssue.rejected }
        }
        return try await exchange(input, link: server.link)
    }

    public func renew(_ account: Account) async throws -> Account {
        guard let link = account.embyLink else { throw PlaybackIssue.rejected }
        return try await exchange(account, link: link)
    }

    private func exchange(_ input: Account, link: Link) async throws -> Account {
        struct PublicInfo: Decodable { let Id: String }
        struct Access: Decodable { let LocalUserId, AccessToken: String }
        struct User: Decodable { let Id, Name: String }
        guard input.source == .emby, input.address.scheme?.lowercased() == "https" else { throw PlaybackIssue.invalidAddress }
        try Task.checkCancellation()
        let data = try await send(URLRequest(url: input.address.appending(path: "System/Info/Public")))
        guard try JSONDecoder().decode(PublicInfo.self, from: data).Id == link.server else { throw PlaybackIssue.rejected }
        try Task.checkCancellation()
        let url = try HTTP.query(input.address.appending(path: "Connect/Exchange"),
            ["format": "json", "ConnectUserId": link.user])
        var request = URLRequest(url: url)
        request.setValue(link.access, forHTTPHeaderField: "X-Emby-Token")
        request.setValue(Jellyfin(input).authorization, forHTTPHeaderField: "X-Emby-Authorization")
        let session = try JSONDecoder().decode(Access.self, from: await send(request))
        guard Emby.validID(session.LocalUserId), Self.validToken(session.AccessToken),
            input.userID.isEmpty || input.userID == session.LocalUserId else { throw PlaybackIssue.rejected }
        try Task.checkCancellation()
        var identity = URLRequest(url: input.address.appending(path: "Users/" + session.LocalUserId))
        identity.setValue(session.AccessToken, forHTTPHeaderField: "X-Emby-Token")
        identity.setValue(Jellyfin(input).authorization, forHTTPHeaderField: "Authorization")
        let user = try JSONDecoder().decode(User.self, from: await send(identity))
        guard user.Id == session.LocalUserId, !user.Name.isEmpty else { throw PlaybackIssue.rejected }
        var result = try Account(source: .emby, address: input.address.absoluteString, username: user.Name,
            secret: session.AccessToken, userID: user.Id, id: input.scope.connectionID, profileID: input.profileID,
            name: input.name)
        result.embyLink = link
        return result
    }
}
