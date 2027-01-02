import Accelerate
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

    var cacheKey: NSString { "\(logo == true)/\(backdrop)/\(width)/\(id.utf8.count):\(id)/\(tag ?? "")" as NSString }

    public static func images(
        for film: Film, still: Bool = false, cinematic: Bool = false, hideSpoilers: Bool = false
    ) -> [Self] {
        var images = [Self]()
        if cinematic, let id = film.backdropID ?? film.seriesID {
            images.append(Self(id, tag: film.backdropTag, backdrop: true, width: 1440))
        }
        if still || cinematic, !(hideSpoilers && film.unwatchedEpisode), let id = film.stillID {
            images.append(Self(id, tag: film.stillTag, width: cinematic ? 1280 : 640))
        }
        if let id = film.imageID, !(hideSpoilers && film.unwatchedEpisode && film.usesEpisodePoster),
            images.last?.id != id || images.last?.backdrop == true
        {
            images.append(Self(id, tag: film.imageTag, width: cinematic ? 1280 : 640))
        }
        return images
    }

    /// The compact player uses 46 pt posters even on the detail screen.
    public static func compactPosters(for film: Film, hideSpoilers: Bool = false) -> [Self] {
        images(for: film, hideSpoilers: hideSpoilers).map { Self($0.id, tag: $0.tag, width: 160) }
    }

    /// Reuse an older full-size poster locally. Never request it from the server.
    var originalPoster: Self? {
        width == 160 && !backdrop && logo != true ? Self(id, tag: tag) : nil
    }

    public var preview: Self? {
        width > 640 && !backdrop ? Self(id, tag: tag) : nil
    }
}

@MainActor
public final class ArtworkStore {
    /// The original and its optional soft fill have the same cache lifetime.
    public struct Bitmap: Sendable {
        public let image: CGImage
        public let fill: CGImage?
    }

    private final class Entry: Sendable {
        let data: Data
        let bitmap: Bitmap
        var cost: Int {
            let fillBytes = bitmap.fill.map { $0.bytesPerRow * $0.height } ?? 0
            return bitmap.image.bytesPerRow * bitmap.image.height + fillBytes + data.count
        }

        init?(_ bytes: Data, width: Int) {
            guard width > 0, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let decoded = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: min(1280, width) * 3 / 2,
                    ] as CFDictionary)
            else { return nil }
            // Only cinematic requests use the full-width backing layer. Prepare it
            // in the existing decode task, never during layout or scrolling.
            bitmap = Bitmap(image: decoded, fill: width >= 1280 ? Self.softFill(decoded) : nil)
            data = bytes
        }

        private static func softFill(_ image: CGImage) -> CGImage? {
            let scale = min(1, 64.0 / Double(max(image.width, image.height)))
            let w = max(1, Int((Double(image.width) * scale).rounded()))
            let h = max(1, Int((Double(image.height) * scale).rounded()))
            guard let canvas = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                let pixels = canvas.data else { return nil }
            canvas.interpolationQuality = .high
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

            // Two small box passes soften both axes. Extend the edges so bright
            // artwork doesn't pick up a dark border when enlarged.
            let kernel = UInt32(min(w, h) / 8 * 2 + 1)
            guard kernel > 1 else { return canvas.makeImage() }
            var input = vImage_Buffer(data: pixels, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
            var scratch = input
            scratch.data = .allocate(byteCount: w * h * 4, alignment: 16)
            defer { scratch.data.deallocate() }
            let flags = vImage_Flags(kvImageEdgeExtend)
            guard vImageBoxConvolve_ARGB8888(&input, &scratch, nil, 0, 0, kernel, kernel, nil, flags) == kvImageNoError,
                vImageBoxConvolve_ARGB8888(&scratch, &input, nil, 0, 0, kernel, kernel, nil, flags) == kvImageNoError
            else { return nil }
            return canvas.makeImage()
        }
    }

    private let cache = NSCache<NSString, Entry>()
    private struct Pending {
        let task: Task<Entry?, Never>
        var readers = 1
    }

    private var pending = [ArtworkKey: Pending]()
    private var unavailable = [ArtworkKey: Date]()
    private let fetch: @Sendable (ArtworkKey) async throws -> Data
    private var disk: (account: Account, vault: Vault)?
    private var prefetch: Task<Void, Never>?
    private var restore: Task<[ArtworkKey: Data], Never>?
    private var budget = MediaBudget.normal
    // Local counters only. No account IDs, titles, URLs or image contents.
    private(set) var joined = 0
    private(set) var abandoned = 0
    private var warming: Task<Void, Never>?
    private var queue = [[ArtworkKey]]()
    private var closed = false

    public convenience init(account: Account, vault: Vault?) {
        let client = Jellyfin(account)
        self.init(
            restore: vault.map { vault in
                Task { (try? await vault.artwork(for: account)) ?? [:] }
            }
        ) { key in
            try await CatalogueReads.$accountID.withValue(account.id) {
                if account.source == .plex {
                    guard key.logo != true else { throw PlaybackIssue.missing }
                    return try await PlexServer(account).image(key.id, backdrop: key.backdrop, width: key.width)
                }
                return try await client.image(key.id, backdrop: key.backdrop, width: key.width, logo: key.logo == true)
            }
        }
        if account.source.isMediaServer, let vault { disk = (account, vault) }
    }

    init(
        restore: Task<[ArtworkKey: Data], Never>? = nil,
        fetch: @escaping @Sendable (ArtworkKey) async throws -> Data
    ) {
        self.restore = restore
        self.fetch = fetch
        cache.totalCostLimit = budget.artworkBytes
        cache.countLimit = 140
    }

    func adapt(to newBudget: MediaBudget) {
        guard budget != newBudget else { return }
        budget = newBudget
        cache.totalCostLimit = budget.artworkBytes
        if budget != .normal {
            pausePreload()
            warming?.cancel()
            queue.removeAll()
            restore?.cancel()
            restore = nil
        }
        if budget == .critical { cache.removeAllObjects() }
    }

    public func cached(_ key: ArtworkKey) -> CGImage? {
        cachedBitmap(key)?.image
    }

    public func cachedBitmap(_ key: ArtworkKey) -> Bitmap? {
        cache.object(forKey: key.cacheKey)?.bitmap
    }

    public func image(_ keys: [ArtworkKey]) async -> CGImage? {
        await bitmap(keys)?.image
    }

    public func bitmap(_ keys: [ArtworkKey]) async -> Bitmap? {
        adapt(to: .current)
        for key in keys {
            guard !closed, !Task.isCancelled else { return nil }
            if let hit = cachedBitmap(key) { return hit }
            if let until = unavailable[key], until > .now { continue }
            let task: Task<Entry?, Never>
            if let existing = pending[key] {
                joined += 1
                pending[key]?.readers += 1
                task = existing.task
            } else {
                task = Task.detached(priority: Task.currentPriority) { [restore, fetch, disk] () -> Entry? in
                    let saved = await restore?.value
                    for candidate in [key, key.originalPoster].compactMap({ $0 }) {
                        guard !Task.isCancelled else { return nil }
                        if let data = saved?[candidate], let entry = Entry(data, width: key.width) { return entry }
                        if let disk, let data = try? await disk.vault.cachedImage(candidate, for: disk.account),
                            !Task.isCancelled, let entry = Entry(data, width: key.width) { return entry }
                    }
                    guard !Task.isCancelled, let data = try? await fetch(key), !Task.isCancelled,
                        let entry = Entry(data, width: key.width) else { return nil }
                    if let disk { try? await disk.vault.saveImage(data, key: key, for: disk.account) }
                    return entry
                }
                pending[key] = Pending(task: task)
            }
            let entry = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                Task { @MainActor [weak self] in self?.releaseReader(key, task: task) }
            }
            guard !closed else { return nil }
            // Only the first returning reader publishes the result. A late
            // cancellation must not clear a replacement or cache a false miss.
            guard pending[key]?.task == task else {
                if let entry, !Task.isCancelled { return entry.bitmap }
                continue
            }
            pending[key] = nil
            if let entry {
                cache.setObject(entry, forKey: key.cacheKey, cost: entry.cost)
                return Task.isCancelled ? nil : entry.bitmap
            }
            // Bound misses even when a whole library is offline. Rebuilding
            // a still-full dictionary on every failure stalls the main actor.
            if unavailable.count >= 256 {
                let oldest = unavailable.sorted { $0.value < $1.value }.prefix(128)
                for (key, _) in oldest { unavailable[key] = nil }
            }
            unavailable[key] = Date().addingTimeInterval(30)
        }
        return nil
    }

    private func releaseReader(_ key: ArtworkKey, task: Task<Entry?, Never>) {
        guard let load = pending[key], load.task == task else { return }
        if load.readers > 1 {
            pending[key]?.readers -= 1
        } else {
            abandoned += 1
            pending[key] = nil
            task.cancel()
        }
    }

    /// The first screen gets a small encrypted cache. Temporary sessions never
    /// write artwork. Visible views join these requests instead of starting more.
    public func preload(_ requests: [[ArtworkKey]], account: Account, vault: Vault?) {
        adapt(to: .current)
        guard budget == .normal, !closed else { return }
        var seen = Set<[ArtworkKey]>()
        var rows = [[ArtworkKey]]()
        for row in requests where !row.isEmpty && seen.insert(row).inserted {
            rows.append(row)
            if rows.count == 14 { break }
        }
        guard queue != rows else { return }
        queue = rows
        warming?.cancel()
        warming = Task(priority: .utility) { [weak self] in
            var snapshot = [ArtworkKey: Data]()
            var bytes = 0
            for row in rows {
                guard !Task.isCancelled, let self, !self.closed else { return }
                _ = await self.image(row)
                // Untagged files keep their own expiry. Rewriting the whole
                // snapshot when one poster changes must not extend it.
                guard vault != nil, let key = row.first(where: { self.cached($0) != nil }),
                    key.tag?.isEmpty == false,
                    snapshot[key] == nil, let data = self.cache.object(forKey: key.cacheKey)?.data,
                    bytes + data.count <= 4 * 1024 * 1024
                else { continue }
                snapshot[key] = data
                bytes += data.count
            }
            guard !Task.isCancelled, let vault, !snapshot.isEmpty,
                await self?.restore?.value != snapshot
            else { return }
            try? await vault.saveArtwork(snapshot, for: account)
        }
    }

    /// Stage compressed images one at a time after the first screen. Avoid
    /// displacing visible decoded bitmaps or using a metered connection.
    public func preloadLibrary(_ keys: [ArtworkKey]) {
        guard let disk, disk.account.source == .jellyfin, !closed, MediaBudget.current == .normal else { return }
        pausePreload()
        prefetch = Task.detached(priority: .background) { [warming] in
            await warming?.value
            var seen = Set<ArtworkKey>()
            let client = Jellyfin(disk.account)
            for key in keys where seen.insert(key).inserted {
                guard !Task.isCancelled, MediaBudget.current == .normal,
                    !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
                do {
                    guard try await disk.vault.needsImage(key, for: disk.account) else { continue }
                    try await Task.sleep(for: .milliseconds(150))
                    let data = try await CatalogueReads.$accountID.withValue(disk.account.id) {
                        try await client.image(key.id, backdrop: key.backdrop, width: key.width,
                            logo: key.logo == true, preload: true)
                    }
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                        CGImageSourceGetCount(source) > 0 else { continue }
                    try await disk.vault.saveImage(data, key: key, for: disk.account)
                } catch PlaybackIssue.missing { continue }
                catch PlaybackIssue.invalidData { continue }
                catch { return }
            }
        }
    }

    public func pausePreload() {
        prefetch?.cancel()
        prefetch = nil
    }

    public func close() {
        closed = true
        pausePreload()
        warming?.cancel()
        restore?.cancel()
        restore = nil
        pending.values.forEach { $0.task.cancel() }
        pending.removeAll()
        cache.removeAllObjects()
        unavailable.removeAll()
    }
}
