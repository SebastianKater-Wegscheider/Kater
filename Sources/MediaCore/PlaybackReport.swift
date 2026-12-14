import Foundation

/// Construct the report from an allowlist. Keep player URLs, error logs, watched
/// titles, identifiers and times out of both the model and its rendered text.
public struct PlaybackReport: Sendable {
    public enum Route: String, Sendable {
        case none = "None"
        case direct = "Direct play"
        case remux = "Direct stream · original video and audio"
        case audioOnly = "Original video · converted audio"
        case transcode = "Server transcode"
        case live = "Live stream"
        case transport = "MPEG-TS · MPV"
        case relay = "MPEG-TS relay"
        case opening = "Opening"
    }
    public enum State: String, Sendable {
        case idle = "Idle"
        case opening = "Opening"
        case reconnecting = "Reconnecting"
        case playing = "Playing"
        case paused = "Paused"
        case failed = "Failed"
    }

    public let text: String

    public init(
        route: Route, state: State, issue: PlaybackIssue?, connected: Set<Source>,
        issues: [Source: PlaybackIssue], missingGuides: Set<Source>, pending: Bool,
        build: [String: String] = [:]
    ) {
        func field(_ key: String, _ pattern: String) -> String? {
            guard let value = build[key] ?? Bundle.main.object(forInfoDictionaryKey: key) as? String,
                value.count <= 30, value.range(of: pattern, options: .regularExpression) != nil
            else { return nil }
            return value
        }
        let version = field("CFBundleShortVersionString", #"^\d+(\.\d+){1,2}\z"#) ?? "development"
        let number = field("CFBundleVersion", #"^\d+(\.\d+){0,2}\z"#) ?? "local"
        let revision = field("PlayerRevision", #"^[0-9a-f]{7,16}(-modified)?\z"#)
        #if os(macOS)
            let platform = "macOS"
        #elseif os(tvOS)
            let platform = "tvOS"
        #else
            let platform = "iOS / iPadOS"
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var rows = [
            "Kater \(version) (\(number))" + (revision.map { " · \($0)" } ?? ""),
            "\(platform) \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "Playback · \(state.rawValue)",
            "Method · \(route.rawValue)",
        ]
        if let issue { rows.append("Playback issue · \(issue.localizedDescription)") }
        for source in Source.allCases {
            if let error = issues[source] {
                rows.append("\(source.rawValue) · \(error.localizedDescription)")
            } else if connected.contains(source) {
                rows.append(
                    "\(source.rawValue) · " + (missingGuides.contains(source) ? "Guide unavailable" : "Connected"))
            }
        }
        if pending { rows.append("Jellyfin · Progress pending") }
        text = rows.joined(separator: "\n")
    }
}
