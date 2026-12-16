import Foundation

/// A read-only folder with a fixed HTTPS origin. Credentials travel only in
/// request headers. FileLibrary persists this record inside the encrypted index.
public struct WebDAV: FileSource, Codable, Sendable {
    public let root: URL
    public let username: String
    private let password: String

    public init(address: String, username: String, password: String) throws {
        let url = try HTTP.address(address)
        guard url.scheme?.lowercased() == "https", url.query == nil, !username.isEmpty,
            !username.contains(":"), !password.isEmpty else { throw PlaybackIssue.invalidAddress }
        root = url.appendingPathComponent("")
        self.username = username
        self.password = password
    }

    private var authorization: String { "Basic " + Data((username + ":" + password).utf8).base64EncodedString() }

    private static func component(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
            && name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    func url(_ path: String) throws -> URL {
        guard root.scheme?.lowercased() == "https" else { throw PlaybackIssue.invalidAddress }
        var result = root
        if !path.isEmpty {
            for part in path.components(separatedBy: "/") {
                guard Self.component(part) else { throw PlaybackIssue.invalidAddress }
                result.append(component: part)
            }
        }
        return result
    }

    public func info(_ path: String) async throws -> FileEntry {
        let entries = try await properties(path, listing: false)
        guard let item = entries.first(where: { $0.path == path }) else { throw PlaybackIssue.missing }
        return item
    }

    public func list(_ path: String) async throws -> [FileEntry] {
        try await properties(path, listing: true)
    }

    public func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        try await HTTPFileSource(url: url(path), authorization: authorization).read("", from: offset, count: count)
    }

    public func stream(_ path: String, from offset: Int64, chunkSize: Int,
        receive: @Sendable (Data, Int64) async throws -> Void) async throws -> Int64 {
        try await HTTPFileSource(url: url(path), authorization: authorization)
            .stream("", from: offset, chunkSize: chunkSize, receive: receive)
    }

    func request(_ path: String, listing: Bool) throws -> URLRequest {
        let target = try url(path)
        var request = URLRequest(url: listing ? target.appendingPathComponent("") : target)
        request.httpMethod = "PROPFIND"
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue(listing ? "1" : "0", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("""
            <?xml version="1.0" encoding="utf-8"?>
            <d:propfind xmlns:d="DAV:"><d:prop>
              <d:resourcetype/><d:getcontentlength/>
            </d:prop></d:propfind>
            """.utf8)
        return request
    }

    private func properties(_ path: String, listing: Bool) async throws -> [FileEntry] {
        let (bytes, result) = try await HTTP.session.bytes(for: request(path, listing: listing))
        defer { bytes.task.cancel() }
        try PlaybackIssue.check(result)
        let limit = 32 * 1024 * 1024
        guard (result as? HTTPURLResponse)?.statusCode == 207, result.expectedContentLength <= limit
        else { throw PlaybackIssue.invalidData }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw PlaybackIssue.invalidData }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try entries(data, path: path, listing: listing)
    }

    func entries(_ data: Data, path: String, listing: Bool) throws -> [FileEntry] {
        guard data.range(of: Data("<!DOCTYPE".utf8)) == nil,
            data.range(of: Data("<!ENTITY".utf8)) == nil, !data.contains(0) else { throw PlaybackIssue.invalidData }
        let parser = XMLParser(data: data)
        let collector = DAVRows()
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = collector
        guard parser.parse(), collector.multistatus else { throw PlaybackIssue.invalidData }
        let folder = try url(path)
        let parent = folder.pathComponents
        var rootSeen = false
        var unique = Set<String>()
        var output: [FileEntry] = []
        for row in collector.rows {
            try Task.checkCancellation()
            guard let raw = row.href, let link = URL(string: raw, relativeTo: folder.appendingPathComponent(""))?.absoluteURL,
                link.host()?.lowercased() == root.host()?.lowercased(), link.scheme?.lowercased() == "https",
                (link.port ?? 443) == (root.port ?? 443), link.query == nil, link.fragment == nil,
                link.user == nil, link.password == nil,
                link.path(percentEncoded: true).range(of: "%2f", options: .caseInsensitive) == nil
            else { throw PlaybackIssue.invalidData }
            let target = link.pathComponents
            guard target.starts(with: parent), target.count <= parent.count + 1 else { throw PlaybackIssue.invalidData }
            guard row.success else { throw PlaybackIssue.rejected }
            var key = path
            if target == parent {
                guard !listing || row.folder else { throw PlaybackIssue.invalidData }
                rootSeen = true
                if listing { continue }
            } else {
                guard listing, let name = target.last, Self.component(name) else { throw PlaybackIssue.invalidData }
                key = path.isEmpty ? name : path + "/" + name
            }
            guard unique.insert(key).inserted else { throw PlaybackIssue.invalidData }
            output.append(FileEntry(path: key, directory: row.folder, size: row.folder ? nil : row.length))
        }
        guard rootSeen else { throw PlaybackIssue.invalidData }
        return output.sorted { $0.path < $1.path }
    }
}

private final class DAVRows: NSObject, XMLParserDelegate {
    struct Row {
        var href: String?
        var success = false
        var folder = false
        var length: Int64?
    }

    private var depth = 0
    private var text = ""
    private var row = Row()
    private var properties = Row()
    private(set) var rows: [Row] = []
    private(set) var multistatus = false

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        depth += 1
        guard depth <= 32, !Task.isCancelled else { parser.abortParsing(); return }
        text = ""
        guard namespaceURI == "DAV:" else { return }
        switch (depth, name) {
        case (1, "multistatus"): multistatus = true
        case (2, "response"): row = Row()
        case (3, "propstat"): properties = Row()
        case (6, "collection"): properties.folder = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
        if text.utf8.count > 16_384 { parser.abortParsing() }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { depth -= 1; text = "" }
        guard namespaceURI == "DAV:" else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (depth, name) {
        case (3, "href"): row.href = value
        case (5, "getcontentlength"):
            if let bytes = Int64(value), bytes >= 0 { properties.length = bytes }
        case (4, "status"): properties.success = value.split(separator: " ").dropFirst().first == "200"
        case (3, "propstat") where properties.success:
            row.success = true
            row.folder = row.folder || properties.folder
            row.length = properties.length ?? row.length
        case (2, "response"): rows.append(row)
        default: break
        }
    }
}
