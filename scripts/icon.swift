// Regenerate Apple TV artwork from the shared Icon Composer vector.
import AppKit
import ImageIO

let root = URL(fileURLWithPath: "Config", isDirectory: true)
let mark = NSImage(contentsOf: root.appending(path: "Kater.icon/Assets/Kater.svg"))!
let testing = CommandLine.arguments.contains("--test")
let indicator = NSImage(contentsOf: root.appending(path: "KaterTest.icon/Assets/Indicator.svg"))!
let catalog = testing ? "TVTest.xcassets" : "TV.xcassets"
let brand = root.appending(path: catalog + "/TVIcon.brandassets")
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

// Apple TV uses the dark appearance. Keep the head separate for parallax.
let backdrop = CGGradient(
    colorSpace: rgb, colorComponents: testing ? [1, 0.82, 0.30, 1, 1, 0.43, 0.08, 1] : [0.28, 0.28, 0.31, 1, 0.08, 0.08, 0.10, 1],
    locations: nil, count: 2)!
let foreground = CGGradient(
    colorSpace: rgb, colorComponents: testing ? [0.21, 0.15, 0.17, 1, 0.09, 0.06, 0.10, 1] : [0.96, 0.96, 0.98, 1, 0.65, 0.65, 0.68, 1],
    locations: nil, count: 2)!

enum Layer { case background, kater, shelf }

func draw(_ layer: Layer, width: Int, height: Int, to url: URL) throws {
    let alpha: CGImageAlphaInfo = layer == .kater ? .premultipliedLast : .noneSkipLast
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: rgb, bitmapInfo: alpha.rawValue)!
    let frame = CGRect(x: 0, y: 0, width: width, height: height)
    if layer != .kater {
        ctx.drawLinearGradient(backdrop, start: CGPoint(x: 0, y: frame.height), end: .zero, options: [])
    }
    if layer != .background {
        let side = frame.height * (layer == .shelf ? 0.72 : 0.94)
        let bounds = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.setShadow(
            offset: CGSize(width: 0, height: -side * 0.022), blur: side * 0.055,
            color: CGColor(gray: 0, alpha: 0.48))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        if testing {
            let inset = side * 0.07
            mark.draw(in: bounds.insetBy(dx: inset, dy: inset).offsetBy(dx: 0, dy: side * 0.057))
            indicator.draw(in: bounds)
        } else {
            mark.draw(in: bounds)
        }
        ctx.setBlendMode(.sourceIn)
        ctx.drawLinearGradient(
            foreground, start: CGPoint(x: frame.midX, y: bounds.maxY - side * 0.18),
            end: CGPoint(x: frame.midX, y: bounds.minY + side * 0.18),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.endTransparencyLayer()
        NSGraphicsContext.restoreGraphicsState()
    }
    guard let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil),
        let image = ctx.makeImage()
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}

for (name, width, height, scales) in [("Home", 400, 240, [1, 2]), ("Store", 1280, 768, [1])] {
    let stack = brand.appending(path: "\(name).imagestack")
    for (layerName, layer) in [("Kater", Layer.kater), ("Background", Layer.background)] {
        let images = stack.appending(path: "\(layerName).imagestacklayer/Content.imageset")
        for scale in scales {
            try draw(
                layer, width: width * scale, height: height * scale,
                to: images.appending(path: "image-\(scale)x.png"))
        }
    }
}

for (name, width) in [("Shelf", 1920), ("Wide", 2320)] {
    for scale in [1, 2] {
        try draw(
            .shelf, width: width * scale, height: 720 * scale,
            to: brand.appending(path: "\(name).imageset/image-\(scale)x.png"))
    }
}
