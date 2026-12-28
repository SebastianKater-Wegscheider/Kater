import Foundation

/// A one-line link is inert until the destination has been confirmed.
public struct MediaLink: Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case strm, strmlnk }
    public let kind: Kind
    public let url: URL
    public var id: String { kind.rawValue + "/" + destination }
    public var destination: String {
        guard let host = url.host(percentEncoded: true) else { return "" }
        return (url.scheme ?? "") + "://" + host + (url.port.map { ":" + String($0) } ?? "")
    }

    private static func strictURL(_ line: String) -> URL? {
        #if !KATER_IOS15
        return URL(string: line, encodingInvalidCharacters: false)
        #else
        guard let url = URL(string: line), url.absoluteString == line else { return nil }
        return url
        #endif
    }

    public init(data: Data, kind: Kind) throws {
        guard data.count <= 8192, let value = String(data: data, encoding: .utf8) else { throw PlaybackIssue.invalidData }
        let line = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.contains(where: { $0.isWhitespace || $0 == "\\" || $0.isNewline }),
            let url = Self.strictURL(line),
            ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
            url.user == nil, url.password == nil, url.fragment == nil, url.host()?.isEmpty == false,
            !url.path.lowercased().contains(".strmlnk"), !url.path.lowercased().contains(".strm"),
            !line.lowercased().contains("kater:"), !line.lowercased().contains("kater-test:"),
            let decoded = line.removingPercentEncoding,
            !decoded.lowercased().contains("kater:"), !decoded.lowercased().contains("kater-test:"),
            !decoded.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw PlaybackIssue.invalidAddress }
        if kind == .strm {
            guard ["mp4", "m4v", "mov", "m3u8", "ts", "mkv", "webm", "m2ts", "avi"].contains(url.pathExtension.lowercased())
            else { throw PlaybackIssue.unsupported }
        }
        self.url = url
        self.kind = kind
    }
}

/// A deep link identifies an already authorised catalogue item. It can never
/// supply credentials, executable commands, callback URLs or remote media.
public struct CatalogueLink: Equatable, Identifiable, Sendable {
    public enum Action: String, CaseIterable, Sendable { case open, play, save, download }
    public let action: Action
    public let connection: UUID
    public let item: String
    public var id: String { action.rawValue + "/" + mediaID }
    public var mediaID: String { connection.uuidString + "/" + item }
    public var url: URL { URL(string: katerURLScheme + "://" + id)! }

    public init?(action: Action, connection: UUID, item: String) {
        guard (1...128).contains(item.count),
            item.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
        else { return nil }
        self.action = action
        self.connection = connection
        self.item = item
    }

    public init?(_ url: URL) {
        guard let parsed = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parsed.scheme == katerURLScheme, let host = parsed.host, let action = Action(rawValue: host),
            parsed.user == nil, parsed.password == nil, parsed.port == nil,
            parsed.query == nil, parsed.fragment == nil, parsed.path == parsed.percentEncodedPath
        else { return nil }
        let path = parsed.path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.count == 3, path[0].isEmpty, let connection = UUID(uuidString: String(path[1])) else { return nil }
        self.init(action: action, connection: connection, item: String(path[2]))
    }
}
