#if os(iOS)
    import AVKit
    import SwiftUI
    #if KATER_IOS15
        import enum MediaCore.ContinuousClock
        import struct MediaCore.Duration
    #endif

    /// A single video surface for inline video, full-screen viewing and PiP.
    /// No second media selection UI can override Jellyfin's stream choice.
    #if !KATER_IOS15
    @Observable
    #endif
    @MainActor
    final class MobilePicture: NSObject, @MainActor AVPictureInPictureControllerDelegate {
        #if KATER_IOS15
        @Published
        private(set) var possible = false
        private var controller: AVPictureInPictureController?
        private var availability: NSKeyValueObservation?
        private var observation: NSKeyValueObservation?
        private weak var layer: AVPlayerLayer?
        private weak var player: AVPlayer?
        private var recovery: Task<Void, Never>?
        private var inPicture = false
        private var detached = false
        private var start: ContinuousClock.Instant?
        #else
        private(set) var possible = false
        @ObservationIgnored private var controller: AVPictureInPictureController?
        @ObservationIgnored private var availability: NSKeyValueObservation?
        @ObservationIgnored private var observation: NSKeyValueObservation?
        @ObservationIgnored private weak var layer: AVPlayerLayer?
        @ObservationIgnored private weak var player: AVPlayer?
        @ObservationIgnored private var recovery: Task<Void, Never>?
        @ObservationIgnored private var inPicture = false
        @ObservationIgnored private var detached = false
        @ObservationIgnored private var start: ContinuousClock.Instant?
        #endif

        func install(_ layer: AVPlayerLayer, playback: Playback) {
            self.layer = layer
            player = playback.player
            layer.player = player
            let center = NotificationCenter.default
            center.addObserver(
                self, selector: #selector(leave), name: UIApplication.didEnterBackgroundNotification, object: nil)
            center.addObserver(
                self, selector: #selector(restore), name: UIApplication.willEnterForegroundNotification, object: nil)
            #if DEBUG && targetEnvironment(simulator)
                playback.displayLayer = layer
                if ProcessInfo.processInfo.arguments.contains("--continuity") { return }
            #endif
            guard AVPictureInPictureController.isPictureInPictureSupported(),
                let pip = AVPictureInPictureController(playerLayer: layer)
            else { return }
            controller = pip
            pip.delegate = self
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            availability = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.possible = self.controller?.isPictureInPicturePossible == true
                }
            }
        }

        func update(_ playback: Playback, fill: Bool) {
            guard let layer else { return }
            let gravity: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
            if layer.videoGravity != gravity { layer.videoGravity = gravity }
            guard start != playback.startedAt else { return }
            let time = playback.startedAt
            start = time
            observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak playback] _, change in
                guard change.newValue == true else { return }
                Task { @MainActor in
                    guard let playback, playback.startedAt == time,
                        playback.player.currentItem != nil
                    else { return }
                    playback.firstPicture = time
                    #if DEBUG && targetEnvironment(simulator)
                        playback.recordFrame(start: time)
                    #endif
                }
            }
        }

        func begin() {
            if controller?.isPictureInPicturePossible == true { controller?.startPictureInPicture() }
        }

        func close() {
            NotificationCenter.default.removeObserver(self)
            observation?.invalidate()
            availability?.invalidate()
            recovery?.cancel()
            controller?.delegate = nil
            controller?.stopPictureInPicture()
            controller = nil
            layer?.player = nil
            layer = nil
            start = nil
            detached = false
            inPicture = false
        }

        // Detach only the picture while background audio and remote commands continue.
        @objc private func leave() {
            recovery?.cancel()
            guard !inPicture, let player, !player.isExternalPlaybackActive else { return }
            detached = true
            layer?.player = nil
        }

        @objc private func restore() {
            guard detached else { return }
            detached = false
            layer?.player = player
            guard let layer, let player, let item = player.currentItem else { return }
            recovery = Task { [weak self, weak layer, weak player, weak item] in
                try? await Task.sleep(for: .milliseconds(850))
                guard !Task.isCancelled, self?.inPicture == false,
                    let layer, let player, let item, layer.player === player, player.currentItem === item,
                    !layer.isReadyForDisplay, !player.isExternalPlaybackActive, item.status == .readyToPlay,
                    UIApplication.shared.applicationState == .active, player.timeControlStatus == .playing
                else { return }
                let time = item.currentTime()
                if time.isNumeric { _ = await item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) }
            }
        }

        func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
            inPicture = true
            restore()
        }
        func pictureInPictureController(
            _ controller: AVPictureInPictureController,
            failedToStartPictureInPictureWithError error: any Error
        ) {
            pictureInPictureControllerDidStopPictureInPicture(controller)
        }
        func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
            inPicture = false
            if UIApplication.shared.applicationState == .background { leave() }
        }
        func pictureInPictureController(
            _ controller: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void
        ) {
            restore()
            completion(layer?.superlayer != nil)
        }
    }

    struct MobileVideo: UIViewRepresentable {
        final class Canvas: UIView {
            override class var layerClass: AnyClass { AVPlayerLayer.self }
            var video: AVPlayerLayer { layer as! AVPlayerLayer }
        }
        #if KATER_IOS15
        @EnvironmentObject private var playback: Playback
        #else
        @Environment(Playback.self) private var playback
        #endif
        let picture: MobilePicture
        let fill: Bool
        func makeCoordinator() -> MobilePicture { picture }
        func makeUIView(context: Context) -> Canvas {
            let view = Canvas()
            picture.install(view.video, playback: playback)
            return view
        }
        func updateUIView(_ view: Canvas, context: Context) {
            picture.update(playback, fill: fill)
        }
        static func dismantleUIView(_ view: Canvas, coordinator: MobilePicture) { coordinator.close() }
    }

    struct VideoRoutes: UIViewRepresentable {
        func makeUIView(context: Context) -> AVRoutePickerView {
            let view = AVRoutePickerView()
            view.prioritizesVideoDevices = true
            view.tintColor = .white
            view.activeTintColor = .systemBlue
            return view
        }
        func updateUIView(_ view: AVRoutePickerView, context: Context) {}
    }
#endif
