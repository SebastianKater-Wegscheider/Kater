import AVKit
import MediaCore
import SwiftUI

struct NowPlaying: View {
    let recover: () -> Void
    @Environment(Playback.self) private var playback
    @Environment(Library.self) private var library
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    @State private var visible = true
    @State private var languages = false
    #if os(iOS)
        @State private var browsing = false
    #endif
    @State private var timer: Task<Void, Never>?
    #if os(macOS)
        @State private var shortcuts: Any?
    #endif

    private var showingControls: Bool {
        playback.ready && (visible || playback.paused || voiceOver)
    }

    private var controlShadeHeight: CGFloat {
        #if os(tvOS)
            265
        #else
            168
        #endif
    }

    private var captionInset: CGFloat {
        #if os(tvOS)
            // The Siri Remote timeline and its track buttons sit above the TV safe area.
            showingControls || playback.showsTimeline ? 230 : 34
        #else
            showingControls ? 96 : 34
        #endif
    }

    private var attachSurface: Bool {
        #if os(macOS)
            playback.ready || playback.choice?.isLive == true
        #else
            playback.choice != nil
        #endif
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            #if os(iOS)
                if playback.issue == nil {
                    mobilePlayer.sheet(isPresented: $browsing) {
                        PlayerBrowser()
                            .preferredColorScheme(.dark)
                            .presentationBackground(Color(uiColor: .secondarySystemBackground))
                            .presentationDetents(largeText ? [.large] : [.medium, .large])
                            .presentationDragIndicator(.visible)
                    }
                    .onChange(of: playback.nextEpisode?.id) { _, next in
                        if next != nil { browsing = false }
                    }
                }
            #else
                if playback.issue == nil, attachSurface {
                    NativePlayer(player: playback.player)
                        .id(playback.startedAt)
                        .ignoresSafeArea()
                        .allowsHitTesting(playback.ready)
                        .accessibilityHidden(!playback.ready)
                        .onChange(of: playback.ready, initial: true) { _, ready in
                            if ready { showControls() }
                        }
                        #if os(macOS)
                            .onContinuousHover { event in if case .active = event { showControls() } }
                        #endif
                }
            #endif
            if let error = playback.issue {
                status {
                    VStack(spacing: 20) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).accessibilityHidden(true)
                        Text(playback.choice?.title ?? "Playback").font(.title2.bold())
                        Text(error.localizedDescription).multilineTextAlignment(.center)
                        let layout = largeText ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout())
                        layout {
                            Button("Back") { playback.stop() }
                            if error == .progressConflict {
                                Button("Choose Position", action: recover).buttonStyle(.glassProminent)
                            } else if error == .rejected, playback.choice?.isLive == false {
                                Button("Sign In Again", action: recover).buttonStyle(.glassProminent)
                            } else {
                                Button("Try Again") { playback.retry() }.buttonStyle(.glassProminent)
                            }
                        }
                        #if !os(macOS)
                            ReportButton()
                        #endif
                    }.padding(28)
                }
            } else if !playback.ready {
                VStack(spacing: 12) {
                    ProgressView()
                    if playback.reconnecting { Text("Reconnecting…") }
                    #if !os(iOS)
                        Button("Cancel") { playback.stop() }
                    #endif
                }
            }
            if let time = playback.seekPreview, playback.ready {
                Text(time.timestamp).font(.title2.monospacedDigit().bold())
                    .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.black.opacity(solid ? 1 : 0.82), in: Capsule())
                    .accessibilityLabel("Playback position " + time.timestamp)
                    .allowsHitTesting(false)
            }
            #if !os(iOS)
                if let text = playback.displayedCaption, playback.ready {
                    VStack {
                        Spacer()
                        Text(text).font(.title2.weight(.semibold))
                            .multilineTextAlignment(.center).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.black.opacity(0.90), in: RoundedRectangle(cornerRadius: 5))
                            .padding(.horizontal, 16)
                            .padding(.bottom, captionInset)
                    }.allowsHitTesting(false)
                }
                if showingControls {
                    if !solid {
                        LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: controlShadeHeight)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    VStack {
                        HStack {
                            Button {
                                playback.stop()
                            } label: {
                                Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                            }.accessibilityIdentifier("playback.close")
                            if !largeText, case .channel(let channel, _) = playback.choice {
                                LiveTitle(channel: channel).allowsHitTesting(false)
                            }
                            Spacer(minLength: 0)
                            if let marker = playback.skipMarker { skip(marker) }
                            if playback.canPlayNext { playNextButton }
                            if playback.ticket != nil {
                                Button {
                                    languages = true
                                } label: {
                                    if largeText {
                                        Label("Audio & Subtitles", systemImage: "captions.bubble").labelStyle(.iconOnly)
                                    } else {
                                        Label("Audio & Subtitles", systemImage: "captions.bubble")
                                    }
                                }.accessibilityIdentifier("playback.tracks")
                            } else if playback.channelOrder.canStep {
                                Button {
                                    playback.step(forward: false, in: library)
                                } label: {
                                    Label("Previous channel", systemImage: "backward.end").labelStyle(.iconOnly)
                                }
                                Button {
                                    playback.step(forward: true, in: library)
                                } label: {
                                    Label("Next channel", systemImage: "forward.end").labelStyle(.iconOnly)
                                }
                            }
                        }.buttonStyle(.glass).controlSize(.large)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .padding(.vertical, 6).padding(.horizontal, 8)
                            .background(alignment: .top) {
                                if solid {
                                    RoundedRectangle(cornerRadius: 24).fill(.black)
                                }
                            }
                        if largeText, case .channel(let channel, _) = playback.choice {
                            Text(channel.name).font(.subheadline.bold()).lineLimit(1)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(.black.opacity(solid ? 1 : 0.88), in: RoundedRectangle(cornerRadius: 12))
                                .allowsHitTesting(false)
                        }
                        if let fallback = playback.fallback { Text(fallback).padding().background(.black.opacity(0.8)) }
                        if playback.reportFailed {
                            Text("Progress hasn’t synced.").padding().background(.black.opacity(0.8))
                        }
                        Spacer()
                    }.padding(18).transition(.opacity)
                }
            #endif
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: playback.issue) { _, issue in
            if issue == .rejected, case .film(_, let account) = playback.choice {
                library.requestLogin(for: account)
            }
        }
        .sheet(isPresented: $languages) {
            if let ticket = playback.ticket {
                LanguageSheet(ticket: ticket)
                    #if os(macOS)
                        .frame(width: 440, height: 420)
                    #elseif os(iOS)
                        .presentationDetents(largeText ? [.large] : [.medium, .large])
                        .presentationDragIndicator(.visible)
                    #endif
            }
        }
        #if os(tvOS)
            .onExitCommand { playback.stop() }
            .onPlayPauseCommand {
                playback.toggle()
                showControls()
            }
            .onMoveCommand { _ in showControls() }
        #endif
        #if !os(iOS)
            .onChange(of: playback.paused) { _, _ in showControls() }
            .onChange(of: languages) { _, open in
                if open { timer?.cancel() } else { showControls() }
            }
        #endif
        #if os(macOS)
            .onAppear {
                shortcuts = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.window === NSApp.keyWindow, event.window?.sheetParent == nil,
                        event.window?.attachedSheet == nil,
                        event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
                    else { return event }
                    switch event.keyCode {
                    case 53: playback.stop()
                    case 49: playback.toggle()
                    case 123: playback.seek(-10)
                    case 124: playback.seek(10)
                    case 125, 126:
                        guard playback.canStep else { return event }
                        if !event.isARepeat { playback.step(forward: event.keyCode == 125, in: library) }
                    default:
                        if event.charactersIgnoringModifiers == "f" {
                            event.window?.toggleFullScreen(nil)
                        } else {
                            return event
                        }
                    }
                    return nil
                }
            }
        #endif
        .onDisappear {
            timer?.cancel()
            #if os(macOS)
                if let shortcuts {
                    NSEvent.removeMonitor(shortcuts)
                    self.shortcuts = nil
                }
            #endif
        }
    }

    #if os(iOS)
        // The toolbar belongs to the navigation bar. AVKit owns the entire video
        // area, including its native full-screen and Picture in Picture controls.
        private func browserButton(_ name: String) -> some View {
            Button {
                browsing = true
            } label: {
                Label(name, systemImage: "list.bullet.rectangle")
            }.accessibilityIdentifier("playback.browse").disabled(!playback.ready)
        }

        private var mobilePlayer: some View {
            NavigationStack {
                GeometryReader { bounds in
                    let portrait = bounds.size.height > bounds.size.width
                    VStack(alignment: .leading, spacing: 0) {
                        NativePlayer(player: playback.player)
                            .id(playback.startedAt)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .allowsHitTesting(playback.ready)
                            .accessibilityHidden(!playback.ready)
                        if portrait || playback.fallback != nil || playback.reportFailed {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 8) {
                                    if let fallback = playback.fallback { Text(fallback) }
                                    if playback.reportFailed { Text("Progress hasn’t synced.") }
                                    if portrait {
                                        switch playback.choice {
                                        case .film(let film, _):
                                            Text(film.title).font(.title2.bold())
                                            Text(
                                                [film.episode, film.year.map(String.init), film.runningTime]
                                                    .compactMap { $0 }.joined(separator: " · ")
                                            )
                                            .font(.subheadline).foregroundStyle(.secondary)
                                            if !film.overview.isEmpty { Text(film.overview).lineSpacing(3) }
                                        case .channel(let channel, _):
                                            LiveTitle(channel: channel)
                                        case nil: EmptyView()
                                        }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                            }.scrollBounceBehavior(.basedOnSize)
                                .frame(maxHeight: portrait ? bounds.size.height * 0.39 : 58)
                        }
                    }
                }
                .background(.black)
                .navigationTitle(playback.choice?.title ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            playback.stop()
                        } label: {
                            Label("Close", systemImage: "xmark")
                        }.accessibilityIdentifier("playback.close")
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        if let marker = playback.skipMarker { skip(marker) }
                        if playback.canPlayNext { playNextButton }
                        if playback.canStep {
                            browserButton("Channels")
                        } else if case .film(let film, _) = playback.choice, film.isEpisode,
                            library.catalogue.title(for: film) != nil
                        {
                            browserButton("Episodes")
                        }
                        if let ticket = playback.ticket, ticket.audio.count > 1 || !ticket.captions.isEmpty {
                            Button {
                                languages = true
                            } label: {
                                Label("Audio & Subtitles", systemImage: "captions.bubble")
                            }.accessibilityIdentifier("playback.tracks").disabled(!playback.ready)
                        } else if playback.canStep {
                            Button {
                                playback.step(forward: false, in: library)
                            } label: {
                                Label("Previous channel", systemImage: "backward.end")
                            }
                            Button {
                                playback.step(forward: true, in: library)
                            } label: {
                                Label("Next channel", systemImage: "forward.end")
                            }
                        }
                    }
                }
            }
        }
    #endif

    private var playNextButton: some View {
        Button {
            playback.playNextNow()
        } label: {
            Label("Next Episode", systemImage: "forward.end.fill").labelStyle(.iconOnly)
        }.accessibilityIdentifier("playback.next")
    }

    private func skip(_ marker: MediaSegment) -> some View {
        Button(marker.kind == "Intro" ? "Skip Intro" : "Skip Credits") {
            playback.seek(to: marker.end)
        }.accessibilityIdentifier("playback.skip")
    }

    @ViewBuilder private func status<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(iOS)
            ScrollView {
                content().frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        #else
            content()
        #endif
    }

    private func showControls() {
        timer?.cancel()
        visible = true
        timer = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { visible = false }
            }
        }
    }

}

private struct LiveTitle: View {
    let channel: Channel
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).font(.headline)
                if let show = channel.current(at: tick.date) {
                    ViewThatFits(in: .horizontal) {
                        Text("\(show.title) · until \(show.end.formatted(date: .omitted, time: .shortened))")
                        Text(show.title)
                    }.font(.subheadline)
                }
            }
            .foregroundStyle(.white).lineLimit(1).truncationMode(.tail)
            .accessibilityElement(children: .combine)
        }
    }
}

extension Playback {
    var canStep: Bool { choice?.isLive == true && channelOrder.canStep }

    func step(forward: Bool, in library: Library) {
        guard case .channel(let channel, _) = choice else { return }
        guard let nextID = channelOrder.neighbour(of: channel.id, forward: forward),
            let target = library.channels.first(where: { $0.id == nextID })
        else { return }
        if let account = library.account(for: target) { play(.channel(target, account)) }
    }
}

struct LanguageSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(Playback.self) private var playback
    let ticket: Ticket

    var body: some View {
        NavigationStack {
            List {
                Section("Audio") {
                    ForEach(ticket.audio) { track in
                        row(track.label, selected: track.id == ticket.audioIndex) {
                            playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                        }
                    }
                }
                Section("Subtitles") {
                    row("Off", selected: ticket.captionIndex < 0) {
                        playback.changeTracks(audio: ticket.audioIndex, captions: -1)
                    }
                    ForEach(ticket.captions) { track in
                        row(track.label, selected: track.id == ticket.captionIndex) {
                            playback.changeTracks(audio: ticket.audioIndex, captions: track.id)
                        }.accessibilityIdentifier("subtitle." + String(track.id))
                    }
                }
                #if !os(iOS)
                    Button("Done") { dismiss() }
                #endif
            }
            .navigationTitle(typeSize.isAccessibilitySize ? "Tracks" : "Audio & Subtitles")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            #endif
        }
    }

    private func row(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            if !selected { action() }
        } label: {
            HStack {
                Text(label).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true)
                }
            }
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#if os(macOS)
    private struct NativePlayer: NSViewRepresentable {
        let player: AVPlayer
        @Environment(Playback.self) private var playback
        final class Coordinator {
            var observation: NSKeyValueObservation?
        }
        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeNSView(context: Context) -> AVPlayerView {
            let view = AVPlayerView()
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                    let start = playback.startedAt
                    let method = playback.ticket?.method ?? "Live"
                    context.coordinator.observation = view.observe(\.isReadyForDisplay, options: [.new]) { _, change in
                        guard change.newValue == true else { return }
                        let duration = start.duration(to: .now)
                        let line = "ReadyForDisplay \(method) \(duration)\n"
                        FileHandle.standardOutput.write(Data(line.utf8))
                    }
                }
            #endif
            view.player = player
            view.controlsStyle = .floating
            view.showsSharingServiceButton = false
            view.showsFullScreenToggleButton = false
            view.allowsPictureInPicturePlayback = true
            return view
        }

        func updateNSView(_ view: AVPlayerView, context: Context) {
            if view.player !== player { view.player = player }
        }

        static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
            coordinator.observation?.invalidate()
            view.player = nil
        }
    }
#else
    private struct NativePlayer: UIViewControllerRepresentable {
        let player: AVPlayer
        @Environment(Playback.self) private var playback

        @MainActor
        final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
            var observation: NSKeyValueObservation?

            #if os(iOS)
                private weak var view: AVPlayerViewController?
                private weak var player: AVPlayer?
                private var pictureInPicture = false
                private var detached = false
                var recovery: Task<Void, Never>?

                private weak var caption: UILabel?
                var pictureObservation: NSKeyValueObservation?

                func installOverlay(in controller: AVPlayerViewController, playback: Playback) {
                    let start = playback.startedAt
                    pictureObservation = controller.observe(\.isReadyForDisplay, options: [.initial, .new]) {
                        [weak playback] _, change in
                        guard change.newValue == true else { return }
                        Task { @MainActor in
                            if playback?.startedAt == start { playback?.firstPicture = start }
                        }
                    }
                    guard let overlay = controller.contentOverlayView else { return }
                    // Server-delivered text travels with the video in AVKit full screen.
                    let label = UILabel()
                    label.translatesAutoresizingMaskIntoConstraints = false
                    label.numberOfLines = 0
                    label.font = .preferredFont(forTextStyle: .headline)
                    label.adjustsFontForContentSizeCategory = true
                    label.textAlignment = .center
                    label.textColor = .white
                    label.backgroundColor = UIColor.black.withAlphaComponent(0.82)
                    label.layer.cornerRadius = 4
                    label.clipsToBounds = true
                    label.isUserInteractionEnabled = false
                    label.isAccessibilityElement = true
                    label.accessibilityTraits = .staticText
                    overlay.addSubview(label)
                    let safe = overlay.safeAreaLayoutGuide
                    NSLayoutConstraint.activate([
                        label.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
                        label.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, multiplier: 0.92),
                        label.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -80),
                    ])
                    caption = label
                    updateCaption(playback.displayedCaption)
                }

                func updateCaption(_ text: String?) {
                    caption?.text = text
                    caption?.isHidden = text == nil
                }

                func observe(_ view: AVPlayerViewController, player: AVPlayer) {
                    self.view = view
                    self.player = player
                    let center = NotificationCenter.default
                    center.addObserver(
                        self, selector: #selector(leave),
                        name: UIApplication.didEnterBackgroundNotification, object: nil)
                    center.addObserver(
                        self, selector: #selector(restore),
                        name: UIApplication.willEnterForegroundNotification, object: nil)
                }

                func update(_ player: AVPlayer) {
                    self.player = player
                    if !detached, view?.player !== player { view?.player = player }
                }

                // Detach only the local presentation. Keep the stream, audio
                // session, playback clock and remote commands alive.
                @objc private func leave() {
                    recovery?.cancel()
                    guard !pictureInPicture, let player, !player.isExternalPlaybackActive else { return }
                    detached = true
                    view?.player = nil
                }

                @objc private func restore() {
                    guard detached else { return }
                    detached = false
                    view?.player = player
                    guard let view, let player, let item = player.currentItem else { return }
                    recovery = Task { [weak self, weak view, weak player, weak item] in
                        try? await Task.sleep(for: .milliseconds(850))
                        guard !Task.isCancelled, self?.pictureInPicture == false,
                            let view, let player, let item, view.player === player, player.currentItem === item,
                            !view.isReadyForDisplay, !player.isExternalPlaybackActive, item.status == .readyToPlay,
                            UIApplication.shared.applicationState == .active, player.timeControlStatus == .playing
                        else { return }
                        // A live decoder may keep advancing sound without producing a new picture.
                        // Ask for the current frame on this item without a new provider request.
                        let time = item.currentTime()
                        if time.isNumeric {
                            _ = await item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                        }
                    }
                }

                func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) {
                    pictureInPicture = true
                    restore()
                }

                func playerViewController(
                    _ controller: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error
                ) {
                    pictureInPicture = false
                    if UIApplication.shared.applicationState == .background { leave() }
                }

                func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
                    pictureInPicture = false
                    if UIApplication.shared.applicationState == .background { leave() }
                }
            #elseif os(tvOS)
                weak var playback: Playback?
                private var transition = 0

                func playerViewController(
                    _ playerViewController: AVPlayerViewController,
                    willTransitionToVisibilityOfTransportBar visible: Bool,
                    with coordinator: any AVPlayerViewControllerAnimationCoordinator
                ) {
                    transition += 1
                    if visible {
                        playback?.showsTimeline = true
                    } else {
                        // Keep the caption clear until AVKit has finished its own fade.
                        let current = transition
                        coordinator.addCoordinatedAnimations(nil) { [weak self] finished in
                            Task { @MainActor in
                                guard finished, let self, self.transition == current else { return }
                                self.playback?.showsTimeline = false
                            }
                        }
                    }
                }
            #endif
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let view = AVPlayerViewController()
            view.delegate = context.coordinator
            #if os(tvOS)
                context.coordinator.playback = playback
            #endif
            #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                    playback.displayController = view
                    let start = playback.startedAt
                    context.coordinator.observation = view.observe(\.isReadyForDisplay, options: [.new]) {
                        [weak player, weak playback] _, change in
                        guard change.newValue == true else { return }
                        let elapsed = start.duration(to: .now).components
                        let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
                        Task { @MainActor in
                            guard let player, let item = player.currentItem, playback?.startedAt == start else {
                                return
                            }
                            let method = playback?.ticket?.method ?? "Live"
                            playback?.displayedFrame = start
                            let seconds = item.currentTime().seconds
                            guard seconds.isFinite else { return }
                            // Collect only synthetic timings. No titles, URLs or server responses.
                            let location = URL.cachesDirectory.appending(component: "local-fixture-frames")
                            var frames = (try? String(contentsOf: location, encoding: .utf8)) ?? ""
                            frames += "\(method) \(ms) \(seconds)\n"
                            try? frames.write(to: location, atomically: true, encoding: .utf8)
                        }
                    }
                }
            #endif
            #if os(iOS)
                // The same remote controls must work on a car-only launch.
                view.updatesNowPlayingInfoCenter = false
                context.coordinator.observe(view, player: player)
                context.coordinator.installOverlay(in: view, playback: playback)
            #endif
            view.player = player
            view.allowsPictureInPicturePlayback = true
            #if os(iOS)
                view.canStartPictureInPictureAutomaticallyFromInline = true
                view.exitsFullScreenWhenPlaybackEnds = true
                #if DEBUG && targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--continuity") {
                        view.allowsPictureInPicturePlayback = false
                    }
                #endif
            #endif
            return view
        }
        func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
            #if os(iOS)
                context.coordinator.update(player)
                context.coordinator.updateCaption(playback.ready ? playback.displayedCaption : nil)
            #else
                if view.player !== player { view.player = player }
            #endif
        }
        static func dismantleUIViewController(_ view: AVPlayerViewController, coordinator: Coordinator) {
            view.delegate = nil
            #if os(iOS)
                coordinator.recovery?.cancel()
                coordinator.pictureObservation?.invalidate()
                NotificationCenter.default.removeObserver(coordinator)
            #elseif os(tvOS)
                coordinator.playback = nil
            #endif
            coordinator.observation?.invalidate()
            view.player = nil
        }
    }
#endif
