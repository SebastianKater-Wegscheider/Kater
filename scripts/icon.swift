// Draw the Mac development icon directly at each target size.
import AppKit
import ImageIO

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(_ pixels: Int, to path: URL) throws {
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
        space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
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
    ctx.saveGState()
    ctx.setShadow(offset: .init(width: 0, height: -12 * scale), blur: 20 * scale, color: color(0x000000, 0.32))
    ctx.addPath(outline)
    ctx.setFillColor(color(0x192138))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(outline)
    ctx.clip()
    gradient(
        [color(0x101833), color(0x5D527E), color(0xFF885D), color(0xFFD58D)],
        from: .init(x: 485, y: 95), to: .init(x: 610, y: 752))
    let glow = CGGradient(
        colorsSpace: rgb, colors: [color(0xFFF2A2, 0.55), color(0xFFE2A0, 0)] as CFArray, locations: nil)!
    ctx.drawRadialGradient(
        glow, startCenter: .init(x: 745, y: 550), startRadius: 10,
        endCenter: .init(x: 745, y: 550), endRadius: 360, options: [])
    ctx.setFillColor(color(0xFFE7A6))
    ctx.fillEllipse(in: CGRect(x: 682, y: 453, width: 170, height: 170))
    func ridge(_ points: [(Int, Int)], _ tint: Int) {
        ctx.beginPath()
        ctx.move(to: .init(x: 0, y: 1024))
        for (x, y) in points { ctx.addLine(to: .init(x: x, y: y)) }
        ctx.addLine(to: .init(x: 1024, y: 1024))
        ctx.closePath()
        ctx.setFillColor(color(tint))
        ctx.fillPath()
    }
    ridge([(0, 630), (290, 484), (555, 630), (689, 554), (763, 590), (966, 471)], 0xAD505E)
    ridge([(0, 478), (188, 551), (462, 684), (621, 641), (805, 598), (980, 553)], 0x633C61)
    ridge([(0, 694), (1024, 694)], 0xF9926B)
    ridge([(0, 555), (183, 651), (576, 754), (388, 800), (750, 1004), (1024, 1024)], 0x202242)
    ridge([(0, 997), (526, 892), (744, 771), (676, 749), (1024, 618)], 0x312341)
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
    ctx.addPath(outline)
    ctx.setStrokeColor(color(0xFFFFFF, 0.25))
    ctx.setLineWidth(9)
    ctx.strokePath()

    let dest = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let suffix = multiplier == 1 ? "" : "@2x"
        try draw(size * multiplier, to: folder.appending(component: "icon_\(size)x\(size)\(suffix).png"))
    }
}
