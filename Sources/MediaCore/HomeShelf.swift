import Foundation

// The TV extension also compiles this file outside MediaCore.
#if KATER_TEST
    let katerURLScheme = "kater-test"
#else
    let katerURLScheme = "kater"
#endif

/// Shared with the tvOS extension. Keep account identifiers, credentials,
/// server URLs and the rest of the library inside the containing app.
public struct HomeShelf: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let token: UUID
        public let title: String
        public let progress: Double
        public let artwork: UUID

        public init(token: UUID, title: String, position: Double, duration: Double, artwork: UUID) {
            self.token = token
            self.title = String(title.prefix(160))
            self.artwork = artwork
            progress = position.isFinite && duration.isFinite && duration > 0 ? min(1, max(0, position / duration)) : 0
        }

        public var imageName: String { artwork.uuidString + ".jpg" }
    }

    public struct Section: Codable, Equatable, Sendable {
        public let title: String
        public let items: [Item]

        public init(title: String, items: [Item]) {
            self.title = title
            self.items = Array(items.prefix(6))
        }
    }

    public struct Link: Equatable, Sendable {
        public let token: UUID
        public let play: Bool

        public init(token: UUID, play: Bool) {
            self.token = token
            self.play = play
        }

        public var url: URL {
            URL(string: katerURLScheme + "://shelf/" + (play ? "play/" : "open/") + token.uuidString)!
        }

        public init?(_ url: URL) {
            guard let token = UUID(uuidString: url.lastPathComponent) else { return nil }
            self.init(token: token, play: url.absoluteString.hasPrefix(katerURLScheme + "://shelf/play/"))
            guard self.url.absoluteString == url.absoluteString else { return nil }
        }
    }

    public let sections: [Section]
    public let expires: Date

    public init(sections: [Section], now: Date = .now) {
        self.sections = sections.filter { !$0.items.isEmpty }
        expires = now.addingTimeInterval(24 * 60 * 60)
    }

    public static func eligible(enabled: Bool, profiles: Int, protected: Bool, locked: Bool) -> Bool {
        enabled && profiles == 1 && !protected && !locked
    }

    public static func read(from directory: URL, now: Date = .now) -> HomeShelf? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("shelf.json")),
            let snapshot = try? JSONDecoder().decode(Self.self, from: data),
            snapshot.expires > now, !snapshot.sections.isEmpty else { return nil }
        return snapshot
    }

    public func write(to directory: URL) throws {
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent("shelf.json"), options: .atomic)
    }

    #if os(tvOS)
        public static var directory: URL? {
            guard let bundle = Bundle.main.bundleIdentifier else { return nil }
            let id = Bundle.main.object(forInfoDictionaryKey: "KaterShelfGroup") as? String ?? "group." + bundle + ".topshelf"
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)?
                .appendingPathComponent("Library/Caches/KaterTopShelf", isDirectory: true)
        }
    #endif
}
