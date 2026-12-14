import AVKit
import MediaCore
import SwiftUI

struct NowPlaying: View {
    var opening = false
    let recover: () -> Void
    @Environment(Playback.self) private var playback
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    @State private var visible = true
    @State private var languages = false
    @State private var info = false
    @State private var browsing = false
    #if os(tvOS)
        @FocusState private var browserFocused: Bool
    #endif
    #if os(macOS)
        @Environment(MacNavigation.self) private var mac
        private var miniature: Bool { mac.mini }
    #else
        private var miniature: Bool { false }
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
                    MobilePlayer(presented: !opening, browsing: $browsing).sheet(isPresented: $browsing) {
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
                if playback.issue == nil, let mpv = playback.mpv {
                    mpv.video(fill: false)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                        .onChange(of: playback.ready, initial: true) { _, ready in if ready { showControls() } }
                        #if os(macOS)
                            .onContinuousHover { event in if case .active = event { showControls() } }
                            .onTapGesture { playback.toggle(); showControls() }
                        #else
                            .focusable(!showingControls)
                            .onTapGesture { showControls() }
                        #endif
                } else if playback.issue == nil, attachSurface {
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
                        Text(locale.label(
                            playback.audioChoice == nil
                                ? error.localizedDescription
                                : "The selected audio needs conversion. Choose another track to keep server transcoding off."
                        ))
                        .multilineTextAlignment(.center)
                        let layout = largeText ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout())
                        layout {
                            Button("Back") { playback.stop() }
                            if let versions = playback.versionChoice?.versions {
                                Menu("Versions") { VersionButtons(versions: versions) {} }
                                    .buttonStyle(.glassProminent)
                            } else if let choice = playback.audioChoice {
                                Menu("Choose Audio") {
                                    ForEach(choice.tracks) { track in
                                        Button(track.label) { playback.chooseAudio(track) }
                                    }
                                }.buttonStyle(.glassProminent)
                            } else if error == .progressConflict {
                                Button("Choose Position", action: recover).buttonStyle(.glassProminent)
                            } else if error == .rejected, playback.choice?.isLive == false {
                                Button("Sign In Again", action: recover).buttonStyle(.glassProminent)
                            } else {
                                Button("Try Again") { playback.retry() }.buttonStyle(.glassProminent)
                                if let versions = playback.ticket?.versions, versions.count > 1 {
                                    Menu("Versions") { VersionButtons(versions: versions) {} }
                                }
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
            // On iPhone and iPad the timeline already shows the destination.
            // A second time badge would sit directly on top of Play/Pause.
            #if !os(iOS)
                if let time = playback.seekPreview, playback.ready {
                    ScrubPreview(seconds: time).id(playback.startedAt)
                        .accessibilityLabel("Playback position " + time.timestamp)
                }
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
                            #if os(macOS)
                                Button {
                                    mac.present(playback, library: library, compact: !mac.mini)
                                } label: {
                                    Label(
                                        mac.mini ? "Expand Player" : "Mini Player",
                                        systemImage: mac.mini ? "arrow.up.left.and.arrow.down.right" : "pip.enter"
                                    )
                                    .labelStyle(.iconOnly)
                                }.help(mac.mini ? "Expand Player" : "Mini Player")
                            #endif
                            if !miniature {
                                if !largeText, case .channel(let channel, _) = playback.choice {
                                    LiveTitle(channel: channel).allowsHitTesting(false)
                                }
                                Spacer(minLength: 0)
                                if let marker = playback.skipMarker { skip(marker) }
                                if playback.canPlayNext { playNextButton }
                                if playback.canStep {
                                    browserButton("Channels").labelStyle(.iconOnly)
                                } else if case .film(let film, _) = playback.choice, film.isEpisode,
                                    library.catalogue.title(for: film) != nil
                                {
                                    browserButton("Episodes").labelStyle(.iconOnly)
                                }
                                Menu {
                                    Button { info = true } label: { Label("Playback Info", systemImage: "info.circle") }
                                    LiveSeekButtons()
                                } label: {
                                    Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
                                }.accessibilityIdentifier("playback.options")
                                if playback.ticket != nil {
                                    Button {
                                        languages = true
                                    } label: {
                                        if largeText {
                                            Label("Audio & Subtitles", systemImage: "captions.bubble").labelStyle(
                                                .iconOnly)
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
                            }
                        }.buttonStyle(.glass).controlSize(.large)
                            #if os(tvOS)
                                .focusSection()
                            #endif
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
                        if let fallback = playback.fallback { Text(locale.label(fallback)).padding().background(.black.opacity(0.8)) }
                        if playback.reportFailed {
                            Text("Progress hasn’t synced.").padding().background(.black.opacity(0.8))
                        }
                        Spacer()
                        if playback.mpv != nil {
                            FileTransport { showControls() }
                        }
                    }.padding(18).transition(.opacity)
                }
            #endif
        }
        .overlay(alignment: .top) {
            if let next = playback.pendingChannel {
                HStack {
                    StationMark(channel: next).id(next.id)
                    VStack(alignment: .leading) {
                        Text(next.name).font(.headline)
                        if let title = next.current(at: .now)?.title { Text(title).font(.subheadline) }
                    }
                }
                .foregroundStyle(.white).lineLimit(1).padding(12)
                .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 14))
                .padding(.top, 86).allowsHitTesting(false)
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: playback.issue) { _, issue in
            if issue == .rejected, case .film(_, let account) = playback.choice {
                library.requestLogin(for: account)
            }
        }
        #if !os(iOS)
            .sheet(isPresented: $browsing) {
                PlayerBrowser()
                    #if os(macOS)
                        .frame(minWidth: 470, minHeight: 440)
                    #endif
            }
            .onChange(of: browsing) { _, open in
                if open { timer?.cancel() } else { showControls() }
            }
            .sheet(isPresented: $info) { PlaybackDetails() }
            .onChange(of: info) { _, open in
                if open { timer?.cancel() } else { showControls() }
            }
            .sheet(isPresented: $languages) {
                if let ticket = playback.ticket {
                    LanguageSheet(ticket: ticket)
                        #if os(macOS)
                            .frame(width: 440, height: 420)
                        #endif
                }
            }
        #endif
        #if os(tvOS)
            .onExitCommand { playback.stop() }
            .onPlayPauseCommand {
                playback.toggle()
                showControls()
            }
            .onMoveCommand { direction in
                if playback.mpv != nil, !showingControls {
                    if direction == .left { playback.seek(-10) }
                    if direction == .right { playback.seek(10) }
                }
                showControls()
                if direction == .up && (playback.canStep || playback.ticket?.item.isEpisode == true) {
                    browserFocused = true
                }
            }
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
                        !mac.detached || event.window === mac.videoWindow,
                        !(event.window?.firstResponder is NSTextView),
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

    private func browserButton(_ name: String) -> some View {
        Button {
            browsing = true
        } label: {
            Label(name, systemImage: "list.bullet.rectangle")
        }.accessibilityIdentifier("playback.browse").disabled(!playback.ready)
            #if os(tvOS)
                .focused($browserFocused)
            #endif
    }

    private var playNextButton: some View {
        Button {
            playback.playNextNow()
        } label: {
            Label("Next Episode", systemImage: "forward.end.fill").labelStyle(.iconOnly)
        }.accessibilityIdentifier("playback.next")
    }

    private func skip(_ marker: MediaSegment) -> some View {
        Button(marker.skipLabel) {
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

struct LiveTitle: View {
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
        guard let nextID = channelOrder.neighbour(of: pendingChannel?.id ?? channel.id, forward: forward),
            let target = library.stations[nextID]
        else { return }
        if let account = library.account(for: target) { queueChannel(target, account: account) }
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
                        row(
                            ticket.playsOriginalAudio(track) || ViewingPreferences.policy.allowsConversion
                                ? track.label : track.label + " · Needs audio conversion",
                            selected: track.id == ticket.audioIndex
                        ) {
                            playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                        }.disabled(!ticket.playsOriginalAudio(track) && !ViewingPreferences.policy.allowsConversion)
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
#elseif os(tvOS)
    private struct NativePlayer: UIViewControllerRepresentable {
        let player: AVPlayer
        @Environment(Playback.self) private var playback

        @MainActor
        final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
            var observation: NSKeyValueObservation?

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
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let view = AVPlayerViewController()
            // AVKit negotiates the asset's refresh rate and dynamic range when the
            // Apple TV's Match Content settings and the display allow a mode change.
            view.appliesPreferredDisplayCriteriaAutomatically = true
            view.delegate = context.coordinator
            context.coordinator.playback = playback
            #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--local-fixtures") {
                    let start = playback.startedAt
                    context.coordinator.observation = view.observe(\.isReadyForDisplay, options: [.new]) {
                        [weak player, weak playback] _, change in
                        guard change.newValue == true else { return }
                        Task { @MainActor in
                            guard player != nil else { return }
                            playback?.recordFrame(start: start)
                        }
                    }
                }
            #endif
            view.player = player
            view.allowsPictureInPicturePlayback = true
            return view
        }
        func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
            if view.player !== player { view.player = player }
        }
        static func dismantleUIViewController(_ view: AVPlayerViewController, coordinator: Coordinator) {
            view.delegate = nil
            coordinator.playback = nil
            coordinator.observation?.invalidate()
            view.player = nil
        }
    }
#endif
