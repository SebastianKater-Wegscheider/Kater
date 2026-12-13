import CryptoKit
import Foundation

public struct IPTV: Sendable {
    public let account: Account
    public init(_ account: Account) { self.account = account }

    public func load() async throws -> Shelf {
        var shelf = Shelf()
        var guide = account.guide
        switch account.source {
        case .playlist:
            let data = try await HTTP.data(account.address)
            let playlist = try parse(data)
            shelf.channels = playlist.channels
            guide = guide ?? playlist.guide
        case .xtream:
            let result = try await xtream()
            shelf.channels = result
            if guide == nil { guide = try endpoint("xmltv.php") }
        case .jellyfin: throw PlaybackIssue.invalidData
        }
        var seen = Set<String>()
        shelf.channels = shelf.channels.filter { seen.insert($0.id).inserted }
        guard !shelf.channels.isEmpty else { throw PlaybackIssue.invalidData }
        if let guide {
            do {
                let data = try await HTTP.data(guide)
                let ids = Set(shelf.channels.map(\.guideID)).subtracting([""])
                let schedule = try Guide.read(data, ids: ids)
                shelf.applyGuide(schedule, now: Date())
            } catch {
                try Task.checkCancellation()
                shelf.guideFailed = true
            }
        }
        return shelf
    }

    private func channel(_ name: String, _ group: String, _ guideID: String, _ url: URL, _ key: String) -> Channel {
        let hash = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return Channel(id: account.id.uuidString + "/" + hash, name: name, group: group, guideID: guideID, url: url)
    }

    func parse(_ data: Data) throws -> (channels: [Channel], guide: URL?) {
        guard let input = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { throw PlaybackIssue.invalidData }
        var channels: [Channel] = []
        var guide: URL?
        var name = ""
        var id = ""
        var group = ""
        func field(_ line: String, _ attribute: String) -> String {
            guard let start = line.range(of: attribute + "=\"", options: .caseInsensitive) else { return "" }
            return String(line[start.upperBound...].prefix(while: { $0 != "\"" }))
        }
        for row in input.split(whereSeparator: \.isNewline) {
            let line = row.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if line.hasPrefix("#EXTM3U") {
                for key in ["x-tvg-url", "url-tvg", "tvg-url"] {
                    if let first = field(line, key).split(separator: ",").first,
                        let link = URL(
                            string: first.trimmingCharacters(in: .whitespaces),
                            relativeTo: account.address)?.absoluteURL,
                        let address = try? HTTP.address(link.absoluteString)
                    {
                        guide = address
                        break
                    }
                }
            } else if line.hasPrefix("#EXTINF:") {
                var inQuote = false
                name = field(line, "tvg-name")
                for i in line.indices {
                    if line[i] == "\"" { inQuote.toggle() }
                    if line[i] == "," && !inQuote {
                        let title = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
                        if !title.isEmpty { name = title }
                        break
                    }
                }
                id = field(line, "tvg-id")
                group = field(line, "group-title")
            } else if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst(8))
            } else if !line.hasPrefix("#"), !line.isEmpty {
                defer {
                    name = ""
                    group = ""
                    id = ""
                }
                guard let link = URL(string: line, relativeTo: account.address)?.absoluteURL,
                    let url = try? HTTP.address(link.absoluteString), !name.isEmpty
                else { continue }
                channels.append(channel(name, group, id, url, "\(id)|\(name)|\(group)|\(url.path)"))
            }
        }
        return (channels, guide)
    }

    private func endpoint(_ path: String, action: String? = nil) throws -> URL {
        var query = ["username": account.username, "password": account.secret]
        query["action"] = action
        return try HTTP.query(account.address.appending(path: path), query)
    }

    private func api(_ action: String? = nil) async throws -> Data {
        try await HTTP.data(endpoint("player_api.php", action: action))
    }

    private func info() async throws -> [String: Any] {
        let data = try await api()
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let user = json["user_info"] as? [String: Any],
            "\(user["auth"] ?? 0)" == "1", (user["status"] as? String ?? "Active").lowercased() == "active"
        else { throw PlaybackIssue.rejected }
        return user
    }

    public func checkAvailability() async throws {
        guard account.source == .xtream else { return }
        let user = try await info()
        if let limit = Int("\(user["max_connections"] ?? 0)"), limit > 0,
            let active = Int("\(user["active_cons"] ?? 0)"), active >= limit
        {
            throw PlaybackIssue.busy
        }
    }

    private func xtream() async throws -> [Channel] {
        let user = try await info()
        let formats = user["allowed_output_formats"] as? [String] ?? []
        let ext = formats.contains("m3u8") ? "m3u8" : "ts"
        var names: [String: String] = [:]
        if let data = try? await api("get_live_categories"),
            let groups = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        {
            for group in groups {
                names["\(group["category_id"] ?? "")"] = group["category_name"] as? String
            }
        }
        let data = try await api("get_live_streams")
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw PlaybackIssue.invalidData
        }
        return rows.compactMap { row in
            guard let name = row["name"] as? String, let rawID = row["stream_id"],
                let id = Int("\(rawID)")
            else { return nil }
            let url = account.address.appending(component: "live").appending(component: account.username)
                .appending(component: account.secret).appending(component: "\(id).\(ext)")
            let group = names["\(row["category_id"] ?? "")"] ?? ""
            return channel(name, group, row["epg_channel_id"] as? String ?? "", url, String(id))
        }
    }
}

final class Guide: NSObject, XMLParserDelegate {
    private let ids: Set<String>
    private let now: Date
    private var shows: [String: [Programme]] = [:]
    private var slot: (String, Date, Date)?
    private var title = ""
    private var reading = false
    private var root: String?
    private let formatter = DateFormatter()

    init(ids: Set<String>, now: Date) {
        self.ids = ids
        self.now = now
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss Z"
    }

    static func read(_ data: Data, ids: Set<String>, now: Date = Date()) throws -> [String: [Programme]] {
        let parser = XMLParser(data: try uncompressed(data))
        let guide = Guide(ids: ids, now: now)
        parser.delegate = guide
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        let parsed = parser.parse()
        try Task.checkCancellation()
        guard parsed, guide.root == "tv" else { throw PlaybackIssue.invalidData }
        return guide.shows.mapValues { $0.sorted { $0.start < $1.start } }
    }

    private func date(_ string: String) -> Date? {
        let parts = string.split(separator: " ")
        guard let value = parts.first else { return nil }
        let digits = String(value) + (value.count == 12 ? "00" : "")
        return formatter.date(from: digits + " " + (parts.count > 1 ? String(parts[1]) : "+0000"))
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?, attributes a: [String: String]
    ) {
        if Task.isCancelled {
            parser.abortParsing()
            return
        }
        if root == nil { root = elementName }
        if elementName == "programme" {
            slot = nil
            title = ""
            guard let id = a["channel"], ids.contains(id),
                let end = date(a["stop"] ?? ""), end > now,
                let start = date(a["start"] ?? ""), start < end, start < now.addingTimeInterval(48 * 3600)
            else { return }
            slot = (id, start, end)
        }
        if elementName == "title", slot != nil, title.isEmpty { reading = true }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if reading { title += string }
    }
    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?
    ) {
        if elementName == "title" { reading = false }
        if elementName == "programme", let (id, start, end) = slot {
            if !title.isEmpty { shows[id, default: []].append(Programme(title: title, start: start, end: end)) }
            slot = nil
        }
    }
}
