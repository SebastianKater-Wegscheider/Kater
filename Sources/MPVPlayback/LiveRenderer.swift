import AVFoundation
import MPVUI
import SwiftUI

/// Leave MPVUI in charge of surface attachment, PiP and window changes.
/// The transparent sibling locates this player's public platform view only.
@MainActor final class LiveRenderer {
    weak var anchor: MPVPlatformView?
    private weak var video: MPVPlatformVideoPlayer?

    func layer(for player: MPVPlayer) -> AVSampleBufferDisplayLayer? {
        guard let window = anchor?.window else { return nil }
        if video?.window !== window || video?.player !== player || video?.metalLayer.sublayers?.isEmpty != false {
            video = nil
            var ancestor = anchor?.superview
            while let view = ancestor, video == nil {
                video = find(player, in: view)
                ancestor = view.superview
            }
        }
        // MPVUI 0.11 attaches video first, then its separate OSD. Fail closed
        // if that layout changes. Never count the subtitle/overlay surface.
        guard let layers = video?.metalLayer.sublayers, layers.count >= 2,
            let base = layers.first as? AVSampleBufferDisplayLayer,
            layers[1] is AVSampleBufferDisplayLayer, base.isReadyForDisplay else { return nil }
        return base
    }

    private func find(_ player: MPVPlayer, in root: MPVPlatformView) -> MPVPlatformVideoPlayer? {
        if let surface = root as? MPVPlatformVideoPlayer, surface.player === player { return surface }
        for child in root.subviews {
            if let surface = find(player, in: child) { return surface }
        }
        return nil
    }
}

@MainActor struct LiveRendererAnchor {
    let renderer: LiveRenderer
}

#if os(macOS)
    extension LiveRendererAnchor: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ view: NSView, context: Context) { renderer.anchor = view }
    }
#else
    extension LiveRendererAnchor: UIViewRepresentable {
        func makeUIView(context: Context) -> UIView { UIView() }
        func updateUIView(_ view: UIView, context: Context) { renderer.anchor = view }
    }
#endif
