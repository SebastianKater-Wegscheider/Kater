import Foundation

public enum TraktIssue: Error, LocalizedError, Sendable, Equatable {
    case client, denied, expired, access, offline, notFound, invalid, uncertain, throttled(Int)
    public var errorDescription: String? {
        switch self {
        case .client: "Check the Trakt application client ID and registered redirect URI."
        case .denied: "Trakt declined access. Check the account and app permissions."
        case .expired: "The Trakt activation code expired. Request a new code."
        case .access: "Trakt access expired. Unlink and approve a new code."
        case .offline: "Trakt could not be reached. Playback is unaffected."
        case .notFound: "Trakt could not identify this movie or episode unambiguously."
        case .invalid: "Trakt returned an unexpected response."
        case .uncertain: "Trakt may have received a transfer. Retry checks its status without sending it again. Discard it if the status cannot be confirmed."
        case .throttled(let seconds): "Trakt requested a pause. Try again in \(seconds) seconds."
        }
    }
}

public struct TraktCode: Sendable {
    public let url: URL
    public let display: String
    let secret: String
    let interval: Int
    let expires: Date
}

struct TraktAccount: Codable, Sendable, Equatable {
    var client: String
    var redirect: String
    var token: String
    var refresh: String
    var expires: Date
}

/// No server URL, local library ID, filename, account name or title belongs in a lookup.
public struct TraktTitle: Codable, Sendable, Hashable {
    let ids: [String: String]
    let season: Int?
    let episode: Int?
    public let local: Bool
    // A server or a local NFO can also supply a TMDB ID independently of a search.
    private let fromMatch: Bool?
    private let fetchedAt: Date?

    func discardMatch(all: Bool = false, at now: Date = .now, clearedThrough: Date? = nil) -> Bool {
        guard local, ids["tmdb"] != nil, fromMatch != false else { return false }
        // Old queued local TMDB IDs have no verifiable origin or acquisition date.
        if let clearedThrough, let fetchedAt, fetchedAt <= clearedThrough { return true }
        return all || !TMDB.isCurrent(fetchedAt, at: now)
    }
    var kind: String { episode == nil ? "movie" : "episode" }
    var lookupType: String { episode == nil ? "movie" : "show" }

    public init?(film: Film, providers: [String: String], local: Bool = false, match: TMDB.Match? = nil) {
        var ids = TitleMatches.identifiers(providers)
        if let match {
            guard local, match.valid(), match.kind == (film.isEpisode ? .tv : .movie) else { return nil }
            ids["tmdb"] = String(match.id)
        }
        fromMatch = local && ids["tmdb"] != nil ? match != nil : nil
        fetchedAt = match?.fetchedAt
        if film.isEpisode {
            guard film.seriesID != nil, let s = film.seasonNumber, (0...9999).contains(s),
                let e = film.episodeNumber, (1...99999).contains(e) else { return nil }
            season = s
            episode = e
        } else {
            ids["tvdb"] = nil
            season = nil
            episode = nil
        }
        guard !ids.isEmpty else { return nil }
        self.ids = ids
        self.local = local
    }
}

public enum TraktList: String, CaseIterable, Sendable {
    case history = "History", playback = "Progress", ratings = "Ratings"
    var endpoint: String {
        switch self {
        case .history: "history"
        case .playback: "playback"
        case .ratings: "ratings"
        }
    }
}

public struct TraktActivity: Sendable, Identifiable {
    public let id: Int
    public let title: String
    public let date: Date?
    public let progress: Double?
    public let rating: Int?
    let kind: String
    let number: Int
}

struct TraktClient: Sendable {
    struct Reply: Sendable {
        let status: Int
        var data = Data()
        var retry: Int?
    }
    typealias Sender = @Sendable (URLRequest) async throws -> Reply
    let send: Sender
    let sleep: @Sendable (TimeInterval) async throws -> Void
    init(send: @escaping Sender = Self.fetch,
         sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.send = send
        self.sleep = sleep
    }

    private static func fetch(_ request: URLRequest) async throws -> Reply {
        let (bytes, result) = try await HTTP.session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = result as? HTTPURLResponse else { throw TraktIssue.invalid }
        let limit = 4 * 1024 * 1024
        guard response.expectedContentLength <= limit else { throw TraktIssue.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw TraktIssue.invalid }
            data.append(byte)
        }
        return Reply(status: response.statusCode, data: data,
                     retry: response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
    }

    static func valid(_ text: String) -> Bool {
        (1...8192).contains(text.utf8.count) && text.utf8.allSatisfy { (33...126).contains($0) }
    }

    private func request(_ path: String, client: String, token: String? = nil,
                         body: Data? = nil) async throws -> Reply {
        let host = path.hasPrefix("oauth/") ? "auth.trakt.tv" : "api.trakt.tv"
        guard Self.valid(client), let url = URL(string: "https://\(host)/\(path)"), url.host() == host else {
            throw TraktIssue.client
        }
        var req = URLRequest(url: url)
        req.setValue(client, forHTTPHeaderField: "trakt-api-key")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Kater/" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"),
                     forHTTPHeaderField: "User-Agent")
        if let token {
            guard host == "api.trakt.tv", Self.valid(token) else { throw TraktIssue.access }
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let body { req.httpMethod = "POST"; req.httpBody = body }
        try Task.checkCancellation()
        let response = try await send(req)
        try Task.checkCancellation()
        if response.status == 429 { throw TraktIssue.throttled(max(1, response.retry ?? 30)) }
        return response
    }

    private func auth(_ path: String, client: String, fields: [String: String] = [:]) async throws -> Reply {
        var all = fields
        all["client_id"] = client
        return try await request("oauth/" + path, client: client, body: JSONEncoder().encode(all))
    }

    func code(client: String, redirect: String) async throws -> TraktCode {
        struct Code: Decodable {
            let device_code, user_code, verification_url: String
            let interval, expires_in: Int
        }
        guard (8...256).contains(client.utf8.count), client.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }),
              Self.valid(redirect), URL(string: redirect)?.scheme != nil else { throw TraktIssue.client }
        let response = try await auth("device/code", client: client)
        guard response.status == 200 else { throw TraktIssue.client }
        let value = try JSONDecoder().decode(Code.self, from: response.data)
        guard let url = URL(string: value.verification_url), url.scheme == "https",
            ["auth.trakt.tv", "trakt.tv", "app.trakt.tv"].contains(url.host() ?? ""),
            url.user == nil, url.password == nil, url.port == nil, url.path() == "/activate",
            url.query() == nil, url.fragment == nil, Self.valid(value.device_code),
            Self.valid(value.user_code), value.user_code.count <= 32,
            (1...3600).contains(value.interval), (1...86400).contains(value.expires_in)
        else { throw TraktIssue.invalid }
        return TraktCode(url: url, display: value.user_code, secret: value.device_code,
                         interval: value.interval, expires: Date().addingTimeInterval(Double(value.expires_in)))
    }

    private func account(_ data: Data, client: String, redirect: String) throws -> TraktAccount {
        struct Tokens: Decodable {
            let access_token, refresh_token, token_type: String
            let created_at, expires_in: TimeInterval
        }
        let value = try JSONDecoder().decode(Tokens.self, from: data)
        guard value.token_type.lowercased() == "bearer", Self.valid(value.access_token),
              Self.valid(value.refresh_token), value.expires_in > 0,
              (value.created_at + value.expires_in).isFinite else { throw TraktIssue.access }
        return TraktAccount(client: client, redirect: redirect, token: value.access_token, refresh: value.refresh_token,
                            expires: Date(timeIntervalSince1970: value.created_at + value.expires_in))
    }

    func approve(_ code: TraktCode, client: String, redirect: String) async throws -> TraktAccount {
        var delay = code.interval
        while code.expires.timeIntervalSinceNow > Double(delay) {
            try await sleep(Double(delay))
            guard code.expires > Date() else { break }
            do {
                let response = try await auth("device/token", client: client, fields: ["code": code.secret])
                switch response.status {
                case 200: return try account(response.data, client: client, redirect: redirect)
                case 400: continue
                case 418, 403: throw TraktIssue.denied
                case 404, 409, 410: throw TraktIssue.expired
                default: throw TraktIssue.offline
                }
            } catch TraktIssue.throttled(let retry) {
                delay = max(delay + 5, retry)
            }
        }
        throw TraktIssue.expired
    }

    func renew(_ previous: TraktAccount) async throws -> TraktAccount {
        let response = try await auth("token", client: previous.client,
            fields: ["grant_type": "refresh_token", "refresh_token": previous.refresh, "redirect_uri": previous.redirect])
        guard response.status == 200 else { throw response.status >= 500 ? TraktIssue.offline : TraktIssue.access }
        return try account(response.data, client: previous.client, redirect: previous.redirect)
    }

    func revoke(_ account: TraktAccount) async throws {
        let response = try await auth("revoke", client: account.client, fields: ["token": account.token])
        guard (200...299).contains(response.status) else { throw TraktIssue.access }
    }

    func api(_ path: String, _ account: TraktAccount, body: Data? = nil) async throws -> Reply {
        let reply = try await request(path, client: account.client, token: account.token, body: body)
        switch reply.status {
        case 401: throw TraktIssue.access
        case 403: throw TraktIssue.denied
        case 404, 422: throw TraktIssue.notFound
        case 200...299, 409: return reply
        default: throw TraktIssue.offline
        }
    }
}
