import Foundation
import ImageIO

public struct Scenes: Sendable {
    public struct Chapter: Sendable, Identifiable {
        public let id: Int
        public let name: String?
        public let seconds: Double
        let image: Bool
    }

    struct Sheet: Decodable, Sendable {
        let Width, Height, TileWidth, TileHeight, ThumbnailCount, Interval: Int

        var valid: Bool {
            (1...1024).contains(Width) && (1...1024).contains(Height)
                && (1...128).contains(TileWidth) && (1...128).contains(TileHeight)
                && (1...10_000_000).contains(ThumbnailCount) && Interval > 0
                && Width * TileWidth * Height * TileHeight <= 25_000_000
        }
    }

    private struct Metadata: Decodable {
        struct Entry: Decodable {
            let Name: String?
            let StartPositionTicks: Int64
            let ImageTag: String?
        }
        let Chapters: [Entry]?
        let Trickplay: [String: [String: Sheet]]?
    }
    public let chapters: [Chapter]
    let sheet: Sheet?
    let item: String
    let source: String
    let duration: Double

    init(chapters: [Chapter], item: String, source: String, duration: Double) {
        self.item = item
        self.source = source
        self.duration = duration
        self.sheet = nil
        self.chapters = chapters.filter { $0.seconds >= 0 && $0.seconds < duration }.sorted { $0.seconds < $1.seconds }
    }

    init(data: Data, item: String, source: String, duration: Double, useChapters: Bool) throws {
        self.item = item
        self.source = source
        self.duration = duration
        let metadata = try JSONDecoder().decode(Metadata.self, from: data)
        let sizes = metadata.Trickplay?[source]?.values.filter(\.valid).sorted { $0.Width < $1.Width } ?? []
        sheet = sizes.first { $0.Width >= 240 } ?? sizes.last
        chapters = (useChapters ? metadata.Chapters ?? [] : []).enumerated().compactMap { i, value in
            let start = Double(value.StartPositionTicks) / 10_000_000
            guard start >= 0, start < duration else { return nil }
            return Chapter(id: i, name: value.Name, seconds: start, image: value.ImageTag?.isEmpty == false)
        }.sorted { $0.seconds < $1.seconds }
    }

    public func chapter(at seconds: Double) -> Chapter? {
        chapters.last { $0.seconds <= seconds }
    }

    public enum Preview: Hashable, Sendable {
        case tile(page: Int, x: Int, y: Int)
        case chapter(Int)
    }

    public func preview(at seconds: Double) -> Preview? {
        guard seconds.isFinite, seconds >= 0, seconds <= duration else { return nil }
        if let sheet {
            let index = Int(min(Double(sheet.ThumbnailCount - 1), seconds * 1000 / Double(sheet.Interval)))
            let count = sheet.TileWidth * sheet.TileHeight
            return .tile(page: index / count, x: index % sheet.TileWidth, y: (index % count) / sheet.TileWidth)
        }
        return chapterImage(at: seconds)
    }

    func chapterImage(at seconds: Double) -> Preview? {
        guard let chapter = chapter(at: seconds), chapter.image else { return nil }
        return .chapter(chapter.id)
    }
}

/// Session-scoped, memory-only cache. Many slider positions refer to the same JPEG.
/// No video request is made and no signed image URL is persisted.
public actor SceneImages {
    private let client: Jellyfin
    private let scenes: Scenes
    private var cached: (path: String, image: CGImage)?
    private var request: (path: String, task: Task<CGImage?, Never>)?

    public init(client: Jellyfin, scenes: Scenes) {
        self.client = client
        self.scenes = scenes
    }

    public func image(at seconds: Double) async -> CGImage? {
        guard let preview = scenes.preview(at: seconds) else { return nil }
        if let image = await load(preview) { return image }
        guard !Task.isCancelled, let other = scenes.chapterImage(at: seconds), preview != other else { return nil }
        return await load(other)
    }

    private func load(_ preview: Scenes.Preview) async -> CGImage? {
        let path: String
        let query: [String: String]
        var crop: CGRect?
        switch preview {
        case .chapter(let index):
            path = "Items/\(scenes.item)/Images/Chapter/\(index)"
            query = ["maxWidth": "360"]
        case .tile(let page, let x, let y):
            guard let sheet = scenes.sheet else { return nil }
            path = "Videos/\(scenes.item)/Trickplay/\(sheet.Width)/\(page).jpg"
            query = ["mediaSourceId": scenes.source]
            crop = CGRect(x: x * sheet.Width, y: y * sheet.Height, width: sheet.Width, height: sheet.Height)
        }
        if cached?.path != path {
            if request?.path != path {
                request?.task.cancel()
                let task = Task { [client] () -> CGImage? in
                    guard let bytes = try? await client.previewImage(path, query: query), !Task.isCancelled,
                        let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                        let width = properties[kCGImagePropertyPixelWidth] as? Int,
                        let height = properties[kCGImagePropertyPixelHeight] as? Int,
                        width > 0, height > 0, width <= 25_000_000 / height,
                        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                    else { return nil }
                    return image
                }
                request = (path, task)
            }
            guard let task = request?.task else { return nil }
            let image = await task.value
            guard !task.isCancelled else { return nil }
            if request?.path == path { request = nil }
            guard let image else { return nil }
            cached = (path, image)
        }
        guard let image = cached?.image else { return nil }
        if let crop { return image.cropping(to: crop) }
        return image
    }
}

extension Jellyfin {
    public func scenes(for ticket: Ticket) async throws -> Scenes {
        if let scenes = ticket.serverScenes { return scenes }
        let film = ticket.item
        let data = try await request("Items/\(film.itemID)", ["userId": account.userID])
        return try Scenes(
            data: data, item: film.itemID, source: ticket.mediaSource, duration: film.duration,
            useChapters: ticket.hasItemTimeline)
    }
}
