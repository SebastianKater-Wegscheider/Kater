import Foundation

public enum SubtitleIssue: Error, LocalizedError, Equatable, Sendable {
    case credentials, quota, limit, unavailable, invalid, edition, language, empty
    public var errorDescription: String? {
        switch self {
        case .credentials: "Check the OpenSubtitles API key or sign in again."
        case .quota: "The OpenSubtitles download allowance is exhausted. Try again after it resets."
        case .limit: "OpenSubtitles is limiting requests. Wait before trying again."
        case .unavailable: "OpenSubtitles is unavailable. Local subtitles are still available."
        case .invalid: "The subtitle file or server response could not be read."
        case .edition: "This version could not be verified. Enter a title for a manual search."
        case .language: "Choose a subtitle language or enter its OpenSubtitles language code."
        case .empty: "No subtitles found in this language. Try a different title or language."
        }
    }
}

/// Secrets are device-only. The optional account password is exchanged in
/// memory and never forms part of the saved access record.
public struct SubtitleAccess: Codable, Sendable, Equatable {
    var key: String
    var host = "api.opensubtitles.com"
    var token: String?
    public internal(set) var language: String
    var automatic = [UUID: String]()
    public var signedIn: Bool { token != nil }

    public init(key: String, language: String) throws {
        guard Self.header(key) else { throw SubtitleIssue.credentials }
        self.key = key
        self.language = try Self.code(language)
    }

    static func header(_ value: String) -> Bool {
        (1...8192).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    static func code(_ value: String) throws -> String {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: "-")
        let parts = code.split(separator: "-", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ part in
            (2...3).contains(part.count) && part.utf8.allSatisfy({ (97...122).contains($0) })
        }) else { throw SubtitleIssue.language }
        return code
    }
}

public struct SubtitleOption: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let language: String
    public let release: String
    public let exact: Bool
    public let hearingImpaired: Bool
    public let translated: Bool
    public let foreignOnly: Bool
    let fingerprint: String?
    let automatic: Bool
}

public struct SubtitleDownload: Codable, Sendable, Equatable {
    public let option: SubtitleOption
    let text: String
    public internal(set) var delay = 0
    public internal(set) var enabled = true
    public var preview: [Caption] { Captions(vtt: text).preview }
}

struct OpenSubtitles: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> Data
    let send: Send
    init(send: @escaping Send = Self.fetch) { self.send = send }

    private static let agent = "Kater v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
    private static let limit = 4 * 1024 * 1024

    static func fetch(_ request: URLRequest) async throws -> Data {
        do {
            let (bytes, result) = try await HTTP.session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let response = result as? HTTPURLResponse else { throw SubtitleIssue.invalid }
            switch response.statusCode {
            case 200...299: break
            case 401, 403: throw SubtitleIssue.credentials
            case 406: throw SubtitleIssue.quota
            case 429: throw SubtitleIssue.limit
            default: throw SubtitleIssue.unavailable
            }
            guard response.expectedContentLength <= limit else { throw SubtitleIssue.invalid }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw SubtitleIssue.invalid }
                data.append(byte)
            }
            try Task.checkCancellation()
            return data
        } catch let problem as SubtitleIssue { throw problem }
        catch {
            try Task.checkCancellation()
            throw SubtitleIssue.unavailable
        }
    }

    private func api(_ path: String, _ access: SubtitleAccess, query: [String: String] = [:], body: Data? = nil,
                     delete: Bool = false) async throws -> Data {
        guard ["api.opensubtitles.com", "vip-api.opensubtitles.com"].contains(access.host),
              SubtitleAccess.header(access.key),
              var parts = URLComponents(string: "https://\(access.host)/api/v1/\(path)") else { throw SubtitleIssue.credentials }
        if !query.isEmpty {
            parts.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else { throw SubtitleIssue.invalid }
        var request = URLRequest(url: url)
        request.setValue(Self.agent, forHTTPHeaderField: "User-Agent")
        request.setValue(access.key, forHTTPHeaderField: "Api-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = access.token {
            guard SubtitleAccess.header(token) else { throw SubtitleIssue.credentials }
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if delete { request.httpMethod = "DELETE" }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        try Task.checkCancellation()
        let bytes = try await send(request)
        try Task.checkCancellation()
        return bytes
    }

    func login(_ access: SubtitleAccess, username: String, password: String) async throws -> SubtitleAccess {
        struct Reply: Decodable { let token: String; let base_url: String? }
        guard !username.isEmpty, !password.isEmpty else { throw SubtitleIssue.credentials }
        let body = try JSONEncoder().encode(["username": username, "password": password])
        var session = access
        session.token = nil
        session.host = "api.opensubtitles.com"
        let bytes = try await api("login", session, body: body)
        let reply = try JSONDecoder().decode(Reply.self, from: bytes)
        session.host = reply.base_url ?? session.host
        guard SubtitleAccess.header(reply.token),
              ["api.opensubtitles.com", "vip-api.opensubtitles.com"].contains(session.host) else { throw SubtitleIssue.credentials }
        session.token = reply.token
        return session
    }

    func logout(_ access: SubtitleAccess) async throws {
        if access.signedIn { _ = try await api("logout", access, delete: true) }
    }

    func search(_ access: SubtitleAccess, hash: String?, title: String, automatic: Bool) async throws -> [SubtitleOption] {
        struct Page: Decodable {
            struct Result: Decodable {
                struct Attributes: Decodable {
                    struct File: Decodable { let file_id: Int; let file_name: String? }
                    let language: String
                    let moviehash_match, hearing_impaired, ai_translated, machine_translated, foreign_parts_only: Bool?
                    let release: String?
                    let files: [File]
                }
                let attributes: Attributes
            }
            let data: [Result]
            let total_count, total_pages: Int?
        }
        let language = try SubtitleAccess.code(access.language)
        var query = ["languages": language]
        if let hash {
            guard hash.utf8.count == 16, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { throw SubtitleIssue.edition }
            query["moviehash"] = hash
        }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !automatic && !text.isEmpty {
            guard text.count <= 160, !text.contains(where: { $0.isNewline || "/\\".contains($0) }) else { throw SubtitleIssue.invalid }
            query["query"] = text
        }
        guard hash != nil || query["query"] != nil else { throw SubtitleIssue.edition }
        if query["query"] == nil { query["moviehash_match"] = "only" }
        let result = try await api("subtitles", access, query: query)
        let page = try JSONDecoder().decode(Page.self, from: result)
        let complete = (page.total_pages ?? 1) <= 1 && (page.total_count ?? page.data.count) == page.data.count
        var seen = Set<Int>()
        var choices = [SubtitleOption]()
        for row in page.data {
            let detail = row.attributes
            guard detail.language.lowercased() == language, detail.files.count == 1, let file = detail.files.first,
                  file.file_id > 0, seen.insert(file.file_id).inserted else { continue }
            let exact = hash != nil && detail.moviehash_match == true
            if query["query"] == nil && !exact { continue }
            let label = MediaLanguage.first(detail.release, file.file_name) ?? "Subtitle \(file.file_id)"
            let translated = detail.ai_translated == true || detail.machine_translated == true
            let foreign = detail.foreign_parts_only == true
            choices.append(SubtitleOption(id: file.file_id, language: language, release: String(label.prefix(180)),
                exact: exact, hearingImpaired: detail.hearing_impaired == true, translated: translated, foreignOnly: foreign,
                fingerprint: hash, automatic: complete && exact && !translated && !foreign))
        }
        return choices.sorted { $0.exact && !$1.exact }
    }

    static func automatic(_ choices: [SubtitleOption], language: String, hash: String) -> SubtitleOption? {
        let exact = choices.filter { $0.automatic && $0.exact && $0.fingerprint == hash && $0.language == language }
        return exact.count == 1 ? exact[0] : nil
    }

    func download(_ option: SubtitleOption, using access: SubtitleAccess) async throws -> (SubtitleDownload, Int?) {
        struct Request: Encodable { let file_id: Int; let sub_format = "srt" }
        struct Reply: Decodable { let link: String; let remaining: Int? }
        guard option.language == access.language, option.id > 0 else { throw SubtitleIssue.language }
        let data = try await api("download", access, body: JSONEncoder().encode(Request(file_id: option.id)))
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard let url = URL(string: reply.link), url.scheme == "https", url.user == nil, url.password == nil,
              url.fragment == nil, url.port == nil || url.port == 443, let host = url.host()?.lowercased(),
              ["opensubtitles.com","opensubtitles.org"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { throw SubtitleIssue.invalid }
        // The signed link is a separate resource. Never forward the API
        // key, login or bearer token, even to an OpenSubtitles subdomain.
        var request = URLRequest(url: url)
        request.setValue(Self.agent, forHTTPHeaderField: "User-Agent")
        try Task.checkCancellation()
        let bytes = try await send(request)
        try Task.checkCancellation()
        guard bytes.count <= Self.limit, let text = String(data: bytes, encoding: .utf8),
              !text.contains("\0"), !Captions(vtt: text).isEmpty else { throw SubtitleIssue.invalid }
        return (.init(option: option, text: text), reply.remaining)
    }
}
