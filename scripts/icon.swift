// Draw the landscape once per target size. iOS masks its own corners and tvOS moves the foreground independently.
import AppKit
import ImageIO

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

enum Layer { case mac, phone, scenery, play, shelf }

func draw(_ pixels: Int, width: Int? = nil, layer: Layer = .mac, to path: URL) throws {
    let width = width ?? pixels
    let transparent = layer == .mac || layer == .play
    let alpha = transparent ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: width, height: pixels, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: rgb, bitmapInfo: alpha.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)

    func gradient(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
        let grad = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(
            grad, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    let outline = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
        cornerWidth: 188, cornerHeight: 188, transform: nil)
    if layer == .mac {
        ctx.saveGState()
        ctx.setShadow(offset: .init(width: 0, height: -12 * scale), blur: 20 * scale, color: color(0x000000, 0.32))
        ctx.addPath(outline)
        ctx.setFillColor(color(0x192138))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(outline)
        ctx.clip()
    }
    if layer != .play {
        ctx.saveGState()
        let ratio = CGFloat(width) / CGFloat(pixels)
        ctx.scaleBy(x: ratio, y: 1)
        gradient(
            [color(0x101833), color(0x5D527E), color(0xFF885D), color(0xFFD58D)],
            from: .init(x: 485, y: 95), to: .init(x: 610, y: 752))
        let glow = CGGradient(
            colorsSpace: rgb, colors: [color(0xFFF2A2, 0.55), color(0xFFE2A0, 0)] as CFArray, locations: nil)!
        ctx.drawRadialGradient(
            glow, startCenter: .init(x: 745, y: 550), startRadius: 10,
            endCenter: .init(x: 745, y: 550), endRadius: 360, options: [])
        ctx.setFillColor(color(0xFFE7A6))
        ctx.fillEllipse(
            in: CGRect(x: (layer == .mac ? 767 : 840) - 85 / ratio, y: 453, width: 170 / ratio, height: 170))
        func ridge(_ points: [(Int, Int)], _ tint: Int) {
            ctx.beginPath()
            ctx.move(to: .init(x: 0, y: 1024))
            for (x, y) in points { ctx.addLine(to: .init(x: x, y: y)) }
            ctx.addLine(to: .init(x: 1024, y: 1024))
            ctx.closePath()
            ctx.setFillColor(color(tint))
            ctx.fillPath()
        }
        ridge([(0, 630), (290, 484), (555, 630), (689, 554), (763, 590), (966, 471), (1024, 488)], 0xAD505E)
        ridge([(0, 478), (188, 551), (462, 684), (621, 641), (805, 598), (980, 553), (1024, 540)], 0x633C61)
        ridge([(0, 694), (1024, 694)], 0xF9926B)
        ridge([(0, 555), (183, 651), (576, 754), (388, 800), (750, 1004), (1024, 1024)], 0x202242)
        ridge([(0, 997), (526, 892), (744, 771), (676, 749), (1024, 618)], 0x312341)
        ctx.restoreGState()
    }
    if layer != .scenery {
        ctx.saveGState()
        ctx.translateBy(x: (CGFloat(width) / scale - 1024) / 2, y: 0)
        let play = CGMutablePath()
        play.move(to: .init(x: 352, y: 325))
        play.addCurve(to: .init(x: 427, y: 282), control1: .init(x: 352, y: 278), control2: .init(x: 383, y: 257))
        play.addLine(to: .init(x: 722, y: 460))
        play.addCurve(to: .init(x: 722, y: 550), control1: .init(x: 765, y: 485), control2: .init(x: 765, y: 525))
        play.addLine(to: .init(x: 427, y: 726))
        play.addCurve(to: .init(x: 352, y: 683), control1: .init(x: 383, y: 752), control2: .init(x: 352, y: 731))
        play.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: .init(width: 0, height: -14 * scale), blur: 36 * scale, color: color(0x1B0A3B, 0.4))
        ctx.addPath(play)
        ctx.setFillColor(color(0xFFF6F4, 0.77))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(play)
        ctx.setStrokeColor(color(0xFFFFFF, 0.92))
        ctx.setLineWidth(6)
        ctx.strokePath()
        ctx.restoreGState()
    }
    if layer == .mac {
        ctx.addPath(outline)
        ctx.setStrokeColor(color(0xFFFFFF, 0.25))
        ctx.setLineWidth(9)
        ctx.strokePath()

    }
    let dest = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
}

func catalog(_ directory: URL, _ values: [String: Any] = [:]) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var json = values
    json["info"] = ["version": 1, "author": "cloud.kater.player"]
    let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    try (data + Data([10])).write(to: directory.appending(component: "Contents.json"))
}

func images(_ directory: URL, _ layer: Layer, width: Int, height: Int, scales: [Int]) throws {
    let variants = scales.map { ["filename": "image-\($0)x.png", "scale": "\($0)x", "idiom": "tv"] }
    try catalog(directory, ["images": variants])
    for scale in scales {
        try draw(
            height * scale, width: width * scale, layer: layer,
            to: directory.appending(component: "image-\(scale)x.png"))
    }
}

func appAssets(_ root: URL) throws {
    let phone = root.appending(component: "Mobile.xcassets")
    try catalog(phone)
    let icon = phone.appending(component: "AppIcon.appiconset")
    try catalog(
        icon, ["images": [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "Icon.png"]]])
    try draw(1024, layer: .phone, to: icon.appending(component: "Icon.png"))
    let tv = root.appending(component: "TV.xcassets")
    try catalog(tv)
    let brand = tv.appending(component: "TVIcon.brandassets")
    var assets: [[String: String]] = []
    for (name, width, height, scales) in [("Home", 400, 240, [1, 2]), ("Store", 1280, 768, [1])] {
        let filename = name + ".imagestack"
        let stack = brand.appending(component: filename)
        assets.append(["filename": filename, "idiom": "tv", "role": "primary-app-icon", "size": "\(width)x\(height)"])
        let layers = ["Play.imagestacklayer", "Lake.imagestacklayer"]
        try catalog(stack, ["layers": layers.map { ["filename": $0] }])
        for (index, layer) in layers.enumerated() {
            let item = stack.appending(component: layer)
            try catalog(item)
            try images(
                item.appending(component: "Content.imageset"), index == 0 ? .play : .scenery,
                width: width, height: height, scales: scales)
        }
    }
    for (name, width, role) in [("Shelf", 1920, "top-shelf-image"), ("Wide", 2320, "top-shelf-image-wide")] {
        let filename = name + ".imageset"
        assets.append(["filename": filename, "idiom": "tv", "role": role, "size": "\(width)x720"])
        try images(brand.appending(component: filename), .shelf, width: width, height: 720, scales: [1, 2])
    }
    try catalog(brand, ["assets": assets])
}

if CommandLine.arguments.dropFirst().first == "--assets" {
    try appAssets(URL(fileURLWithPath: "Config", isDirectory: true))
    exit(0)
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let suffix = multiplier == 1 ? "" : "@2x"
        try draw(size * multiplier, to: folder.appending(component: "icon_\(size)x\(size)\(suffix).png"))
    }
}
