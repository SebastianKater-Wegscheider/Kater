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

        public var explanation: String? {
            switch self {
            case .none, .opening: nil
            case .direct: "The player reads the original media. No server conversion was requested."
            case .remux: "The server repackages the original video and audio into a compatible stream."
            case .audioOnly: "The server converts the selected audio track and copies the original video."
            case .transcode: "The requested stream allows the server to convert video for playback compatibility or bandwidth."
            case .live: "The player opens the live stream supplied by the provider."
            case .transport: "mpv reads the provider’s transport stream directly."
            case .relay: "Kater repackages the live transport stream locally for AVPlayer."
            }
        }
    }

    public enum Recovery: String, Sendable {
        case localDecoder = "AVPlayer could not open the original stream. Retried with mpv."
        case streamCopy = "mpv could not start. Requested a stream copy with the original tracks."
        case liveAlternative = "Direct live playback could not start. Retried with AVPlayer."
        case reconnect = "The connection dropped. Retried the same source."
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
        engine: PlaybackEngine? = nil, recovery: Recovery? = nil,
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
        if let engine { rows.append("Player · " + engine.rawValue) }
        if let explanation = route.explanation { rows.append(explanation) }
        if let recovery { rows.append("Recovery · " + recovery.rawValue) }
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
