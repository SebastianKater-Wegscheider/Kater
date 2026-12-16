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
        case .jellyfin, .emby, .plex: throw PlaybackIssue.invalidData
        }
        var seen = Set<String>()
        shelf.channels = shelf.channels.filter { seen.insert($0.id).inserted }
        guard !shelf.channels.isEmpty else { throw PlaybackIssue.invalidData }
        if let guide {
            do {
                let ids = Set(shelf.channels.map(\.guideID)).subtracting([""])
                var history = [String: TimeInterval]()
                for channel in shelf.channels {
                    if let archive = channel.catchUp { history[channel.guideID] = archive.history }
                }
                let schedule = try await HTTP.guide(guide, ids: ids, history: history)
                shelf.applyGuide(schedule.programmes, now: Date())
                for i in shelf.channels.indices where shelf.channels[i].logo == nil {
                    shelf.channels[i].logo = schedule.logos[shelf.channels[i].guideID]
                }
            } catch {
                try Task.checkCancellation()
                shelf.guideFailed = true
            }
        }
        return shelf
    }

    private func channel(
        _ name: String, _ group: String, _ guideID: String, _ url: URL, _ key: String, logo: String? = nil
    ) -> Channel {
        let hash = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return Channel(
            id: account.mediaID(hash), name: name, group: group, guideID: guideID, url: url,
            logo: Self.logo(logo, relativeTo: account.address))
    }

    static func logo(_ value: String?, relativeTo base: URL?) -> URL? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
            let url = URL(string: raw, relativeTo: base)?.absoluteURL,
            let address = try? HTTP.address(url.absoluteString),
            address.scheme?.lowercased() == "https" || (address.host() == base?.host() && base?.scheme == "http")
        else { return nil }
        return address
    }

    func parse(_ data: Data) throws -> (channels: [Channel], guide: URL?) {
        guard let input = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { throw PlaybackIssue.invalidData }
        var channels: [Channel] = []
        var guide: URL?
        var name = ""
        var id = ""
        var group = ""
        var logo = ""
        var archive: CatchUp?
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
                logo = field(line, "tvg-logo")
                group = field(line, "group-title")
                archive = CatchUp(mode: field(line, "catchup"), days: field(line, "catchup-days"),
                    template: field(line, "catchup-source"))
            } else if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst(8))
            } else if !line.hasPrefix("#"), !line.isEmpty {
                defer {
                    name = ""
                    group = ""
                    logo = ""
                    archive = nil
                    id = ""
                }
                guard let link = URL(string: line, relativeTo: account.address)?.absoluteURL,
                    let url = try? HTTP.address(link.absoluteString), !name.isEmpty
                else { continue }
                var station = channel(name, group, id, url, "\(id)|\(name)|\(group)|\(url.path)", logo: logo)
                station.catchUp = archive
                channels.append(station)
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

    /// Return the output formats from the same account response that granted access.
    @discardableResult
    public func checkAvailability(releaseDeadline: ContinuousClock.Instant? = nil) async throws -> Set<String> {
        guard account.source == .xtream else { return [] }
        var formats = Set<String>()
        try await Self.waitForRelease(until: releaseDeadline) {
            let user = try await info()
            if let limit = Int("\(user["max_connections"] ?? 0)"), limit > 0,
                let active = Int("\(user["active_cons"] ?? 0)"), active >= limit
            {
                return false
            }
            formats = Set(user["allowed_output_formats"] as? [String] ?? [])
            return true
        }
        return formats
    }

    /// A second stream needs an explicit provider grant. A missing counter or
    /// a delayed zero cannot override a single-stream subscription.
    public func checkMultiview() async throws {
        guard account.source == .xtream else { throw PlaybackIssue.unsupported }
        let user = try await info()
        guard let limit = Int("\(user["max_connections"] ?? "")"),
            let active = Int("\(user["active_cons"] ?? "")"),
            (user["allowed_output_formats"] as? [String])?.contains("m3u8") == true
        else { throw PlaybackIssue.unsupported }
        guard Self.allowsMultiview(limit: limit, active: active) else { throw PlaybackIssue.busy }
    }

    static func allowsMultiview(limit: Int, active: Int) -> Bool {
        limit >= 2 && active >= 0 && max(1, active) < limit
    }

    // Some Xtream servers still count a closed stream for several seconds.
    // Retry only the account lookup, never a request for video.
    static func waitForRelease(
        until deadline: ContinuousClock.Instant?, check: () async throws -> Bool
    ) async throws {
        var delay = Duration.milliseconds(250)
        while true {
            try Task.checkCancellation()
            if try await check() { return }
            guard let deadline, ContinuousClock.now + delay <= deadline else { throw PlaybackIssue.busy }
            try await Task.sleep(for: delay)
            // Poll more closely during an ordinary switch. Back off on
            // providers that retain the previous slot for much longer.
            delay = min(delay + .milliseconds(delay < .milliseconds(700) ? 100 : 350), .seconds(2))
        }
    }

    public func hlsAlternative(for channel: Channel, formats: Set<String>) -> Channel? {
        guard account.source == .xtream, account.owns(channel.id),
            channel.url.pathExtension == "ts", formats.contains("m3u8")
        else { return nil }
        return Channel(
            id: channel.id, name: channel.name, group: channel.group, guideID: channel.guideID,
            url: channel.url.deletingPathExtension().appendingPathExtension("m3u8"),
            programmes: channel.programmes, logo: channel.logo)
    }

    // A single continuous TS connection can be closed immediately. Providers
    // may count outstanding HLS segments long after a channel was stopped.
    static func streamExtension(formats: [String], limit: Int?) -> String {
        if limit == 1, formats.contains("ts") { return "ts" }
        return formats.contains("m3u8") ? "m3u8" : "ts"
    }

    private func xtream() async throws -> [Channel] {
        let user = try await info()
        let formats = user["allowed_output_formats"] as? [String] ?? []
        let ext = Self.streamExtension(formats: formats, limit: Int("\(user["max_connections"] ?? 0)"))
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
            return channel(
                name, group, row["epg_channel_id"] as? String ?? "", url, String(id),
                logo: row["stream_icon"] as? String)
        }
    }
}

final class Guide: NSObject, XMLParserDelegate {
    typealias Schedule = (programmes: [String: [Programme]], logos: [String: URL])
    static let downloadLimit = 512 * 1024 * 1024
    private let ids: Set<String>
    private let now: Date
    private var shows: [String: [Programme]] = [:]
    private var slot: (String, Date, Date)?
    private var fields: [String: String] = [:]
    private var reading: String?
    private var channel: String?
    private var logos: [String: URL] = [:]
    private var source: URL?
    private var root: String?
    private var dates = [String: Date]()
    private let formatter = DateFormatter()
    private var history = [String: TimeInterval]()

    init(ids: Set<String>, now: Date) {
        self.ids = ids
        self.now = now
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss Z"
    }

    static func read(_ data: Data, ids: Set<String>, now: Date = Date()) throws -> [String: [Programme]] {
        try schedule(data, ids: ids, source: nil, now: now).programmes
    }

    static func schedule(file: URL, ids: Set<String>, source: URL?, now: Date = Date(), history: [String: TimeInterval] = [:]) throws -> Schedule {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size > 0, size <= downloadLimit else { throw PlaybackIssue.invalidData }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        if try handle.read(upToCount: 2) == Data([0x1f, 0x8b]) {
            // Raw gzip files still use the separate cap on expanded bytes.
            return try schedule(Data(contentsOf: file, options: .mappedIfSafe), ids: ids, source: source, now: now, history: history)
        }
        guard let stream = InputStream(url: file) else { throw PlaybackIssue.invalidData }
        return try parse(XMLParser(stream: stream), ids: ids, source: source, now: now, history: history)
    }

    static func schedule(_ data: Data, ids: Set<String>, source: URL?, now: Date = Date(), history: [String: TimeInterval] = [:]) throws -> Schedule {
        try parse(XMLParser(data: uncompressed(data)), ids: ids, source: source, now: now, history: history)
    }

    private static func parse(_ parser: XMLParser, ids: Set<String>, source: URL?, now: Date, history: [String: TimeInterval]) throws -> Schedule {
        let guide = Guide(ids: ids, now: now)
        guide.source = source
        guide.history = history
        parser.delegate = guide
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        let parsed = parser.parse()
        try Task.checkCancellation()
        guard parsed, guide.root == "tv" else { throw PlaybackIssue.invalidData }
        return (guide.shows.mapValues { $0.sorted { $0.start < $1.start } }, guide.logos)
    }

    private func date(_ string: String) -> Date? {
        if let date = dates[string] { return date }
        let parts = string.split(separator: " ")
        guard let value = parts.first else { return nil }
        let digits = String(value) + (value.count == 12 ? "00" : "")
        let result = formatter.date(from: digits + " " + (parts.count > 1 ? String(parts[1]) : "+0000"))
        if dates.count < 8192 { dates[string] = result }
        return result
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
        if elementName == "channel" { channel = a["id"].flatMap { ids.contains($0) ? $0 : nil } }
        if elementName == "icon", let channel, logos[channel] == nil {
            logos[channel] = IPTV.logo(a["src"], relativeTo: source)
        }
        if elementName == "programme" {
            slot = nil
            reading = nil
            fields.removeAll(keepingCapacity: true)
            guard let id = a["channel"], ids.contains(id),
                let end = date(a["stop"] ?? ""), end > now.addingTimeInterval(-(history[id] ?? 0)),
                let start = date(a["start"] ?? ""), start < end, start < now.addingTimeInterval(48 * 3600)
            else { return }
            slot = (id, start, end)
        }
        if slot != nil, ["title", "sub-title", "category", "desc"].contains(elementName), fields[elementName] == nil {
            reading = elementName
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let reading else { return }
        let limit = reading == "desc" ? 1600 : 240
        let available = limit - (fields[reading]?.count ?? 0)
        if available > 0 { fields[reading, default: ""] += string.prefix(available) }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let text = String(data: data, encoding: .utf8) { self.parser(parser, foundCharacters: text) }
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?
    ) {
        if elementName == "channel" { channel = nil }
        if elementName == reading {
            fields[elementName] = fields[elementName]?.trimmingCharacters(in: .whitespacesAndNewlines)
            if fields[elementName]?.isEmpty == true { fields[elementName] = nil }
            reading = nil
        }
        if elementName == "programme", let (id, start, end) = slot {
            if let title = fields["title"] {
                shows[id, default: []].append(
                    Programme(
                        title: title, start: start, end: end,
                        subtitle: fields["sub-title"], summary: fields["desc"], category: fields["category"]))
            }
            slot = nil
        }
    }
}

/// A provider must advertise both the replay window and an explicit template.
/// Only the same origin can receive a generated catch-up request.
public struct CatchUp: Codable, Hashable, Sendable {
    let days: Int
    let pattern: String
    let append: Bool

    init?(mode: String, days: String, template: String) {
        guard ["default", "append"].contains(mode.lowercased()), let window = Int(days), (1...31).contains(window),
            template.contains("{utc}") || template.contains("{start}"), template.count < 4096 else { return nil }
        append = mode.lowercased() == "append"
        guard !append || template.hasPrefix("?") || template.hasPrefix("&") else { return nil }
        self.days = window
        pattern = template
    }

    var history: TimeInterval { Double(min(days, 7)) * 86400 }

    func link(for show: Programme, on url: URL, now: Date) -> URL? {
        guard show.start < now, now.timeIntervalSince(show.start) <= history,
            show.end > show.start, show.end.timeIntervalSince(show.start) <= 86400 else { return nil }
        var result = pattern
        let start = Int64(show.start.timeIntervalSince1970)
        let end = Int64(show.end.timeIntervalSince1970)
        for (key, value) in [("utc", start), ("start", start), ("utcend", end),
            ("duration", end - start), ("lutc", Int64(now.timeIntervalSince1970))] {
            for sign in ["$", ""] {
                result = result.replacingOccurrences(of: sign + "{" + key + "}", with: String(value))
            }
        }
        guard !result.contains("{"), !result.contains("}") else { return nil }
        if append {
            result = url.absoluteString + (url.query == nil ? "?" : "&") + result.dropFirst()
        }
        guard let address = try? HTTP.address(result), address.scheme == url.scheme,
            address.host() == url.host(), address.port == url.port, address.user == nil,
            address.password == nil, address.fragment == nil, address != url else { return nil }
        return address
    }
}

extension Channel {
    public func replay(_ programme: Programme, now: Date = .now) -> Channel? {
        guard let link = catchUp?.link(for: programme, on: url, now: now),
            programmes.contains(programme) else { return nil }
        return Channel(id: id, name: name, group: group, guideID: guideID, url: link,
            programmes: programmes, logo: logo, replayTitle: programme.title)
    }
}
