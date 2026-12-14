import Foundation
import ImageIO
import Testing

@testable import MediaCore

@Test func shelfWidthUsesTheViewport() {
    func width(_ available: CGFloat, _ preferred: CGFloat = 220, peek: CGFloat = 0.30) -> CGFloat {
        CatalogueLayout.tileWidth(available: available, spacing: 16, preferred: preferred, peek: peek)
    }
    #expect(width(0) == 0)
    #expect(width(120) == 120)
    #expect(width(358) > 180 && width(358) < 358)
    #expect(width(358, 138) < width(358))
    #expect(width(600) != width(660))
    #expect(width(660, 330) > width(660))
    let television = CatalogueLayout.tileWidth(available: 1740, spacing: 38, preferred: 392, peek: 0)
    #expect(television * 4 + 3 * 38 == 1740)
}

@Test func scrollMaterialIsClampedAndReversible() {
    #expect(CatalogueLayout.blurProgress(top: 28, height: 300) == 0)
    #expect(CatalogueLayout.blurProgress(top: -10, height: 0) == 0)
    #expect(CatalogueLayout.blurProgress(top: -108, height: 300) == 0.5)
    let values = (0...400).map { CatalogueLayout.blurProgress(top: -CGFloat($0), height: 300) }
    #expect(values == values.sorted())
    #expect(Set(values).count == 65)
    #expect(values.last == 1)
}

@Test func snapKeepsOtherShelvesAndShortPagesReachable() {
    func target(_ start: CGFloat, _ end: CGFloat, limit: CGFloat = 1800) -> CGFloat {
        CatalogueLayout.snapTarget(from: start, to: end, hero: 620, limit: limit)
    }
    #expect(target(0, 100) == 0)
    #expect(target(0, 220) == 620)
    #expect(target(620, 480) == 620)
    #expect(target(620, 385) == 0)
    #expect(target(620, 910) == 910)
    #expect(target(1000, 704) == 704)
    #expect(target(0, -30) == -30)
    #expect(target(0, 80, limit: 130) == 130)
    #expect(target(0, 35, limit: 0) == 35)
}

@Test @MainActor func onlyCinematicArtGetsABoundedReusableFill() async throws {
    let rgb = CGColorSpaceCreateDeviceRGB()
    let context = try #require(CGContext(
        data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
        space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 320, height: 360))
    let source = try #require(context.makeImage())
    let buffer = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(buffer, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, source, nil)
    try #require(CGImageDestinationFinalize(destination))
    let bytes = buffer as Data
    let store = ArtworkStore { _ in bytes }
    let poster = ArtworkKey("a", width: 640)
    let hero = ArtworkKey("a", backdrop: true, width: 1440)
    let tile = try #require(await store.bitmap([poster]))
    #expect(tile.fill == nil)
    let bitmap = try #require(await store.bitmap([hero]))
    let fill = try #require(bitmap.fill)
    #expect(fill.width == 64 && fill.height == 36)
    #expect(fill.bytesPerRow * fill.height <= 16 * 1024)
    let data = try #require(fill.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(data))
    #expect(pixels[0] == 255 && pixels[63 * 4] == 0)
    #expect(pixels[32 * 4] > 0 && pixels[32 * 4] < 255)
    #expect(store.cachedBitmap(hero)?.fill === fill)
    #expect(store.cached(hero) === bitmap.image)
    store.close()
    #expect(store.cachedBitmap(hero) == nil)
}
