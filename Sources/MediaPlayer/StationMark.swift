#if os(iOS)
    import ImageIO
    import MediaCore
    import SwiftUI

    struct StationMark: View {
        let channel: Channel
        @State private var artwork: CGImage?
        private static let cache: NSCache<NSURL, CGImage> = {
            let images = NSCache<NSURL, CGImage>()
            images.countLimit = 160
            return images
        }()

        var body: some View {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12))
                if let artwork {
                    Image(decorative: artwork, scale: 2).resizable().scaledToFit().padding(3)
                } else {
                    let initials = channel.name.split(separator: " ").compactMap(\.first)
                    Text(initials.count > 1 ? String(initials.prefix(2)) : String(channel.name.prefix(2)).uppercased())
                        .font(.system(.headline, design: .rounded, weight: .bold)).foregroundStyle(.tint)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .frame(width: 42, height: 38).accessibilityHidden(true)
            .task(id: channel.logo) {
                artwork = nil
                guard let url = channel.logo else { return }
                if let image = Self.cache.object(forKey: url as NSURL) {
                    artwork = image
                    return
                }
                guard let data = try? await channel.logoData(), !Task.isCancelled,
                    let source = CGImageSourceCreateWithData(data as CFData, nil),
                    let image = CGImageSourceCreateThumbnailAtIndex(
                        source, 0,
                        [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: 128,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                        ] as CFDictionary)
                else { return }
                Self.cache.setObject(image, forKey: url as NSURL)
                artwork = image
            }
        }
    }
#endif
