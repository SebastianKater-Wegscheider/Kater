import Foundation
import ImageIO

/// Keys are local to one sign-in. Jellyfin's image tags change when artwork
/// is replaced, even if the associated movie or series keeps the same id.
public struct ArtworkKey: Codable, Hashable, Sendable {
    let id: String
    let tag: String?
    let backdrop: Bool
    let logo: Bool?
    let width: Int

    public init(_ id: String, tag: String? = nil, backdrop: Bool = false, width: Int = 640, logo: Bool = false) {
        self.id = id
        self.tag = tag
        self.backdrop = backdrop
        self.width = width
        self.logo = logo ? true : nil
    }

    var cacheKey: NSString { "\(logo == true)/\(backdrop)/\(width)/\(id)/\(tag ?? "")" as NSString }

    public static func images(for film: Film, still: Bool = false, cinematic: Bool = false) -> [Self] {
        var images = [Self]()
        if cinematic, let id = film.backdropID ?? film.seriesID {
            images.append(Self(id, tag: film.backdropTag, backdrop: true, width: 1440))
        }
        if still || cinematic, let id = film.stillID {
            images.append(Self(id, tag: film.stillTag, width: cinematic ? 1280 : 640))
        }
        if let id = film.imageID, images.last?.id != id || images.last?.backdrop == true {
            images.append(Self(id, tag: film.imageTag, width: cinematic ? 1280 : 640))
        }
        return images
    }

    public var preview: Self? {
        width > 640 && !backdrop ? Self(id, tag: tag) : nil
    }
}

@MainActor
public final class ArtworkStore {
    private final class Entry: Sendable {
        let data: Data
        let image: CGImage
        init?(_ bytes: Data, width: Int) {
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let decoded = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: min(1920, width * 3 / 2),
                    ] as CFDictionary)
            else { return nil }
            image = decoded
            data = bytes
        }
    }

    private let cache = NSCache<NSString, Entry>()
    private var pending = [ArtworkKey: Task<Entry?, Never>]()
    private var unavailable = [ArtworkKey: Date]()
    private let fetch: @Sendable (ArtworkKey) async throws -> Data
    private let restore: Task<[ArtworkKey: Data], Never>?
    private var warming: Task<Void, Never>?
    private var queue = [[ArtworkKey]]()
    private var closed = false

    public convenience init(account: Account, vault: Vault?) {
        let client = Jellyfin(account)
        self.init(
            restore: vault.map { vault in
                Task { (try? await vault.artwork(account.id)) ?? [:] }
            }
        ) { key in
            try await client.image(key.id, backdrop: key.backdrop, width: key.width, logo: key.logo == true)
        }
    }

    init(
        restore: Task<[ArtworkKey: Data], Never>? = nil,
        fetch: @escaping @Sendable (ArtworkKey) async throws -> Data
    ) {
        self.restore = restore
        self.fetch = fetch
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 140
    }

    public func cached(_ key: ArtworkKey) -> CGImage? {
        cache.object(forKey: key.cacheKey)?.image
    }

    public func image(_ keys: [ArtworkKey]) async -> CGImage? {
        for key in keys {
            guard !closed, !Task.isCancelled else { return nil }
            if let image = cached(key) { return image }
            if let until = unavailable[key], until > .now { continue }
            if let task = pending[key] {
                if let entry = await task.value, !closed { return entry.image }
                continue
            }
            let task = Task.detached(priority: Task.currentPriority) { [restore, fetch] () -> Entry? in
                if let data = await restore?.value[key], let entry = Entry(data, width: key.width) { return entry }
                guard !Task.isCancelled, let data = try? await fetch(key), !Task.isCancelled else { return nil }
                return Entry(data, width: key.width)
            }
            pending[key] = task
            let entry = await task.value
            pending[key] = nil
            guard !closed else { return nil }
            if let entry {
                cache.setObject(
                    entry, forKey: key.cacheKey, cost: entry.image.bytesPerRow * entry.image.height + entry.data.count)
                return entry.image
            }
            if unavailable.count >= 256 { unavailable = unavailable.filter { $0.value > .now } }
            unavailable[key] = Date().addingTimeInterval(30)
        }
        return nil
    }

    /// The first screen gets a small encrypted cache. Temporary sessions never
    /// write artwork. Visible views join these requests instead of starting more.
    public func preload(_ requests: [[ArtworkKey]], account: Account, vault: Vault?) {
        var seen = Set<[ArtworkKey]>()
        let rows = Array(requests.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(14))
        guard queue != rows else { return }
        queue = rows
        warming?.cancel()
        warming = Task(priority: .utility) { [weak self] in
            var snapshot = [ArtworkKey: Data]()
            var bytes = 0
            for row in rows {
                guard !Task.isCancelled, let self, !self.closed else { return }
                _ = await self.image(row)
                guard vault != nil, let key = row.first(where: { self.cached($0) != nil }),
                    snapshot[key] == nil, let data = self.cache.object(forKey: key.cacheKey)?.data,
                    bytes + data.count <= 4 * 1024 * 1024
                else { continue }
                snapshot[key] = data
                bytes += data.count
            }
            guard !Task.isCancelled, let vault, !snapshot.isEmpty,
                await self?.restore?.value != snapshot
            else { return }
            try? await vault.saveArtwork(snapshot, accountID: account.id)
        }
    }

    public func close() {
        closed = true
        warming?.cancel()
        restore?.cancel()
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        cache.removeAllObjects()
        unavailable.removeAll()
    }
}
