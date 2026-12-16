import ImageIO
import MediaCore
import SwiftUI

struct StationMark: View {
    let channel: Channel
    @State private var artwork: CGImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12))
            if let artwork {
                Image(decorative: artwork, scale: 2).resizable().scaledToFit().padding(3)
            } else {
                let initials = channel.name.split(separator: " ").compactMap(\.first)
                Text(initials.count > 1 ? String(initials.prefix(2)) : String(channel.name.prefix(2)).uppercased())
                    .font(.system(.headline, design: .rounded, weight: .bold)).foregroundStyle(.primary.opacity(0.78))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(width: 42, height: 38).accessibilityHidden(true)
        .task(id: channel.logo) {
            artwork = nil
            guard channel.logo != nil else { return }
            let image = await StationLogos.shared.image(for: channel)
            if !Task.isCancelled { artwork = image }
        }
    }
}

/// Limit concurrent downloads when flicking through a long guide. Requests for
/// a shared logo join the same task. Decoding never runs on the main actor.
private actor StationLogos {
    static let shared = StationLogos()
    private let cache = NSCache<NSString, CGImage>()
    private var running = [String: Task<CGImage?, Never>]()

    init() {
        cache.countLimit = 200
        cache.totalCostLimit = 12 * 1024 * 1024
    }

    func image(for station: Channel) async -> CGImage? {
        guard let url = station.logo else { return nil }
        let key = String(station.id.prefix(36)) + "/" + url.absoluteString
        if let cached = cache.object(forKey: key as NSString) { return cached }
        // Most rows exposed during a fast scroll disappear within a frame.
        do { try await Task.sleep(for: .milliseconds(90)) } catch { return nil }
        while !Task.isCancelled {
            if let cached = cache.object(forKey: key as NSString) { return cached }
            if let job = running[key] { return await job.value }
            if running.count < 4 { break }
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return nil }
        }
        guard !Task.isCancelled else { return nil }
        let job = Task.detached(priority: .utility) { () -> CGImage? in
            guard let data = try? await station.logoData(),
                let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
        running[key] = job
        let image = await job.value
        running[key] = nil
        if let image { cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height) }
        return image
    }
}
