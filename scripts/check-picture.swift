import CoreGraphics
import Foundation
import ImageIO

// A display-ready callback can precede the first visible frame. Check the
// middle of the synthetic colour bars outside AVKit after foregrounding.
func hasColourBars(_ file: String) -> Bool {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil),
        let frame = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return false }
    let side = 96
    var rgba = [UInt8](repeating: 0, count: side * side * 4)
    return rgba.withUnsafeMutableBytes { pixels in
        guard
            let context = CGContext(
                data: pixels.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: side, height: side))
        var colours = Set<Int>()
        for y in 42...54 {
            for x in 0..<side {
                let offset = (y * side + x) * 4
                var value = 0
                for c in 0..<3 where pixels[offset + c] > 170 { value |= 1 << c }
                if value != 0 && value != 7 { colours.insert(value) }
            }
        }
        if CommandLine.arguments.contains("--bitmap") {
            // A broad white rectangle crosses multiple coloured bars. Sample
            // well inside its edges and away from the test pattern counter.
            for y in 60...67 {
                for x in 35...60 {
                    let offset = (y * side + x) * 4
                    guard (0..<3).allSatisfy({ pixels[offset + $0] > 210 }) else { return false }
                }
            }
        }
        return colours.count >= 5
    }
}

for path in CommandLine.arguments.dropFirst() where path != "--bitmap" {
    guard hasColourBars(path) else {
        print("Missing fixture picture in", URL(fileURLWithPath: path).lastPathComponent)
        exit(1)
    }
}
