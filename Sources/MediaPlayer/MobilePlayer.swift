#if os(iOS)
    import AVKit
    import MediaPlayer
    import MediaCore
    import SwiftUI

    /// One set of controls with one lifetime. No navigation bar or second
    /// language selector around the video, including after rotating the phone.
    struct MobilePlayer: View {
        @Environment(Playback.self) private var playback
        @Environment(Library.self) private var library
        @Environment(\.locale) private var locale
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
        @Environment(\.verticalSizeClass) private var height
        @Environment(\.scenePhase) private var scene
        let presented: Bool
        @Binding var browsing: Bool
        @Binding var panel: ViewingPanel?
        @AppStorage("caption.position") private var captionPosition = "bottom"
        @State private var picture = MobilePicture()
        @State private var fill = false
        @State private var visible = true
        @State private var interaction = 0
        @State private var preview: Double?
        @State private var info = false
        @State private var locked = false
        @State private var initialBrightness: CGFloat?
        @State private var screen: UIScreen?
        @GestureState private var holding = false

        private var shown: Bool { !locked && (visible || voiceOver || browsing || preview != nil || !playback.ready) }
        private var compact: Bool { height == .compact }
        private var fade: Animation? { reduced ? nil : .easeInOut(duration: 0.18) }

        var body: some View {
            ZStack {
                if let mpv = playback.mpv {
                    mpv.video(fill: fill).ignoresSafeArea().accessibilityHidden(true)
                } else {
                    MobileVideo(picture: picture, fill: fill)
                        .ignoresSafeArea().accessibilityHidden(true)
                }
                GeometryReader { area in
                    Color.clear.contentShape(Rectangle())
                        .background(ScreenReader { if screen !== $0 { screen = $0 } })
                        .onTapGesture(count: 2, coordinateSpace: .local) { point in
                            if playback.ticket != nil, point.x < area.size.width * 0.3 { playback.seek(-10) }
                            else if playback.ticket != nil, point.x > area.size.width * 0.7 { playback.seek(10) }
                            else { fill.toggle() }
                        }
                        .onTapGesture {
                            preview = nil
                            if visible { visible = false } else { reveal() }
                        }
                        .simultaneousGesture(MagnifyGesture().onEnded { value in fill = value.magnification > 1 })
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).sequenced(before: DragGesture(minimumDistance: 0))
                            .updating($holding) { value, state, _ in
                                if case .second(true, _) = value { state = true }
                            })
                        .simultaneousGesture(DragGesture(minimumDistance: 18).onChanged { drag in
                            guard let screen, drag.startLocation.x < area.size.width * 0.2,
                                abs(drag.translation.height) > abs(drag.translation.width) else { return }
                            if initialBrightness == nil { initialBrightness = screen.brightness }
                            let change = drag.translation.height / max(120, area.size.height * 0.7)
                            screen.brightness = min(1, max(0.03, (initialBrightness ?? screen.brightness) - change))
                        }.onEnded { _ in initialBrightness = nil })
                        .accessibilityHidden(true)
                    if shown {
                        let length = min(170, max(90, area.size.height - 185))
                        VolumeSlider().frame(width: length, height: 36)
                            .rotationEffect(.degrees(-90)).frame(width: 40, height: length)
                            .position(x: area.size.width - 30, y: area.size.height / 2)
                            .accessibilityLabel("Volume")
                    }
                }
                .allowsHitTesting(!locked)
                .ignoresSafeArea()
                if shown {
                    LinearGradient(
                        colors: [.black.opacity(0.52), .clear, .clear, .black.opacity(0.62)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea().allowsHitTesting(false)
                }
                VStack(spacing: compact ? 4 : 12) {
                    if presented && shown { top }
                    if captionPosition == "top", let text = playback.displayedCaption, playback.ready {
                        StyledCaption(text: text)
                    }
                    Spacer(minLength: 0)
                    if captionPosition != "top", let text = playback.displayedCaption, playback.ready {
                        StyledCaption(text: text).padding(.bottom, captionPosition == "raised" ? 48 : 0)
                    }
                    if shown {
                        footer
                    } else if presented, let marker = playback.skipMarker {
                        Button(marker.skipLabel) { playback.skip(marker) }
                            .buttonStyle(.glass).controlSize(.large)
                            .accessibilityIdentifier("playback.skip")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .padding(.horizontal, compact ? 12 : 18)
                .padding(.vertical, compact ? 6 : 12)
                // A cancelled drag must never remove pause, skip or close from the hierarchy.
                if presented, playback.ready, shown { transport }
                if locked {
                    Button {
                        locked = false
                        reveal()
                    } label: {
                        Label("Unlock Controls", systemImage: "lock.open").padding(14)
                    }.glassEffect(.regular.interactive(), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding()
                }
                if holding && playback.ticket != nil && !locked {
                    Text("2×").font(.headline).padding().glassEffect()
                        .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
                }
            }
            .overlay(alignment: compact ? .leading : .top) {
                if let preview, playback.scenes?.preview(at: preview) != nil || playback.scenes?.chapter(at: preview)?.name != nil {
                    ScrubPreview(seconds: preview).id(playback.startedAt)
                        .frame(maxWidth: compact ? 174 : 280)
                        .padding(.top, compact ? 0 : 86)
                        .padding(.leading, compact ? 8 : 0)
                        .allowsHitTesting(false)
                }
            }
            .foregroundStyle(.white).tint(.white)
            .animation(fade, value: shown)
            .statusBarHidden(!shown)
            .sheet(isPresented: $info) { PlaybackDetails().preferredColorScheme(.dark) }
            .onChange(of: info) { _, _ in reveal() }
            .persistentSystemOverlays(shown ? .automatic : .hidden)
            .accessibilityAction(.escape) { playback.stop() }
            .onChange(of: holding) { _, value in playback.holdForDoubleSpeed(value && !locked) }
            .onDisappear { playback.holdForDoubleSpeed(false) }
            .onChange(of: presented) { _, shown in if shown { reveal() } }
            .onChange(of: scene) { _, phase in
                preview = nil
                if phase == .active { reveal() } else { playback.holdForDoubleSpeed(false) }
            }
            .onChange(of: height) { _, _ in
                preview = nil
                reveal()
            }
            .onChange(of: playback.startedAt) { _, _ in
                preview = nil
                reveal()
            }
            .onChange(of: playback.ready, initial: true) { _, ready in
                if ready {
                    reveal()
                }
            }
            .onChange(of: playback.paused) { _, _ in reveal() }
            .onChange(of: browsing) { _, _ in
                preview = nil
                reveal()
            }
            .onChange(of: playback.skipMarker?.kind) { _, marker in
                if let marker, marker != "Intro" { reveal() }
            }
            .onChange(of: playback.canPlayNext) { _, next in if next { reveal() } }
            .task(id: interaction) {
                guard playback.ready, !playback.paused, !browsing, !voiceOver else { return }
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, !playback.paused, !browsing, !voiceOver, preview == nil else { return }
                visible = false
            }
            .onDisappear { playback.player.defaultRate = 1 }
        }

        private func reveal() {
            interaction += 1
            visible = true
        }

        private var top: some View {
            HStack(spacing: 12) {
                Button {
                    playback.stop()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 48, height: 48).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .fixedSize()
                .accessibilityLabel("Close")
                .accessibilityIdentifier("playback.close")
                Spacer(minLength: 0)
                if playback.ready {
                    HStack(spacing: 0) {
                        if playback.choice?.isLive == true {
                            browse("Channels")
                        } else if case .film(let film, _) = playback.choice, film.isEpisode {
                            browse("Episodes")
                        }
                        if let ticket = playback.ticket, ticket.audio.count > 1 || !ticket.captions.isEmpty || playback.subtitles?.saved != nil {
                            tracks(ticket)
                        }
                        if playback.mpv == nil { VideoRoutes().frame(width: 44, height: 44) }
                        options
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular, in: Capsule())
                    .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .font(.system(size: 19, weight: .semibold)).labelStyle(.iconOnly)
        }

        private func browse(_ title: String) -> some View {
            Button {
                browsing = true
            } label: {
                Label(title, systemImage: "list.bullet.rectangle").frame(width: 46, height: 48).contentShape(
                    Rectangle())
            }.accessibilityIdentifier("playback.browse")
        }

        private var options: some View {
            Menu {
                Button { info = true } label: { Label("Playback Info", systemImage: "info.circle") }
                    .accessibilityIdentifier("playback.info")
                LiveSeekButtons()
                ViewingMenu(panel: $panel)
                if playback.ticket?.item.isEpisode == true { EpisodeOptions() }
                Button { locked = true } label: { Label("Lock Controls", systemImage: "lock") }
                if playback.choice?.isLive == true, let previous = playback.previousChannelID,
                    library.stations[previous] != nil {
                    Button("Last Channel") { playback.returnToPrevious(in: library) }
                }
                Button {
                    fill.toggle()
                    reveal()
                } label: {
                    Label(
                        fill ? "Fit to Screen" : "Fill Screen",
                        systemImage: fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                if playback.mpv?.canStartPiP ?? picture.possible {
                    Button {
                        if let mpv = playback.mpv { mpv.startPiP() } else { picture.begin() }
                    } label: {
                        Label("Picture in Picture", systemImage: "pip.enter")
                    }
                }
                if playback.ticket != nil {
                    Picker(
                        "Playback Speed",
                        selection: Binding(
                            get: { Float(playback.speed) },
                            set: { value in
                                playback.setSpeed(value)
                                reveal()
                            })
                    ) {
                        ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { value in
                            Text("\(value.formatted())×").tag(value)
                        }
                    }.pickerStyle(.menu)
                }
            } label: {
                Label("More", systemImage: "ellipsis").frame(width: 46, height: 48).contentShape(Rectangle())
            }.accessibilityIdentifier("playback.options")
        }

        private func tracks(_ ticket: Ticket) -> some View {
            Menu {
                if !ticket.audio.isEmpty {
                    Section("Audio") {
                        ForEach(ticket.audio) { track in
                            trackButton(
                                ticket.playsOriginalAudio(track) || ViewingPreferences.policy.allowsConversion
                                    ? track.label : track.label + " · Needs audio conversion",
                                selected: track.id == ticket.audioIndex
                            ) {
                                playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                            }.disabled(!ticket.playsOriginalAudio(track) && !ViewingPreferences.policy.allowsConversion)
                                .accessibilityIdentifier("audio.\(track.id)")
                        }
                    }
                }
                if !ticket.captions.isEmpty || playback.subtitles?.saved != nil {
                    Section("Subtitles") {
                        if let session = playback.subtitles, let saved = session.saved {
                            trackButton("OpenSubtitles · " + saved.option.language.uppercased(), selected: session.active != nil) {
                                session.enableSaved()
                            }
                        }
                        trackButton("Off", selected: !playback.usingDownloadedSubtitles && ticket.captionIndex < 0) {
                            playback.changeTracks(audio: ticket.audioIndex, captions: -1)
                        }.accessibilityIdentifier("subtitle.off")
                        ForEach(ticket.captions) { track in
                            trackButton(track.label, selected: !playback.usingDownloadedSubtitles && track.id == ticket.captionIndex) {
                                playback.changeTracks(audio: ticket.audioIndex, captions: track.id)
                            }.accessibilityIdentifier("subtitle.\(track.id)")
                        }
                    }
                }
            } label: {
                Label(
                    "Audio & Subtitles",
                    systemImage: ticket.captionIndex >= 0 || playback.usingDownloadedSubtitles ? "captions.bubble.fill" : "captions.bubble"
                )
                .frame(width: 46, height: 48).contentShape(Rectangle())
            }
            .accessibilityIdentifier("playback.tracks")
            .accessibilityValue(ticket.audio.first(where: { $0.id == ticket.audioIndex })?.label ?? "")
        }

        private func trackButton(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
            Button {
                reveal()
                action()
            } label: {
                if selected { Label(name, systemImage: "checkmark") } else { Text(name) }
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
        }

        private var transport: some View {
            HStack(spacing: compact ? 32 : 22) {
                step(false)
                Button {
                    playback.toggle()
                    reveal()
                } label: {
                    Label(playback.paused ? "Play" : "Pause", systemImage: playback.paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 28, weight: .bold)).frame(width: 52, height: 52)
                }.accessibilityIdentifier("playback.toggle")
                step(true)
            }
            .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
        }

        @ViewBuilder private func step(_ forward: Bool) -> some View {
            if playback.ticket != nil || playback.canStep {
                let live = playback.canStep
                let label =
                    live
                    ? (forward ? "Next channel" : "Previous channel")
                    : (forward ? "Forward 10 seconds" : "Back 10 seconds")
                let icon =
                    live
                    ? (forward ? "forward.end.fill" : "backward.end.fill")
                    : (forward ? "goforward.10" : "gobackward.10")
                Button {
                    if live { playback.step(forward: forward, in: library) } else { playback.seek(forward ? 10 : -10) }
                    reveal()
                } label: {
                    Label(label, systemImage: icon).font(.system(size: 21, weight: .semibold)).frame(
                        width: 32, height: 32)
                }
            }
        }

        private var footer: some View {
            VStack(alignment: .leading, spacing: 6) {
                if let fallback = playback.fallback { Text(locale.label(fallback)).font(.footnote) }
                if playback.reportFailed { Text("Progress hasn’t synced.").font(.footnote) }
                HStack(spacing: 12) {
                    switch playback.choice {
                    case .film(let film, _):
                        VStack(alignment: .leading, spacing: 2) {
                            Text(film.title).font(compact ? .headline : .title3.bold()).lineLimit(1)
                            FinishTime()
                            if let episode = film.episode {
                                Text(episode + " · " + film.name).font(.subheadline).lineLimit(1)
                            }
                        }
                    case .file(let file):
                        VStack(alignment: .leading) {
                            Text(file.item.name).font(.headline).lineLimit(1)
                            FinishTime()
                        }
                    case .channel(let channel, _):
                        LiveTitle(channel: channel)
                        FinishTime()
                    case nil: EmptyView()
                    }
                    Spacer(minLength: 0)
                    if let marker = playback.skipMarker {
                        Button(marker.skipLabel) {
                            playback.skip(marker)
                            reveal()
                        }.buttonStyle(.glass).accessibilityIdentifier("playback.skip")
                    }
                    if playback.canPlayNext {
                        Button {
                            playback.playNextNow()
                        } label: {
                            Label("Next Episode", systemImage: "forward.end.fill")
                        }.buttonStyle(.glass).accessibilityIdentifier("playback.next")
                    }
                }
                if let duration = playback.ticket?.item.duration, duration > 0, duration.isFinite {
                    let time = min(max(preview ?? playback.seekPreview ?? playback.position, 0), duration)
                    HStack(spacing: 12) {
                        Text(time.timestamp)
                        PlaybackSlider(value: time, duration: duration) { value in
                            preview = value
                            if value == nil { reveal() }
                        } commit: { target in
                            playback.seek(to: target)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel("Playback position").accessibilityValue(time.timestamp)
                        Text("−" + (duration - time).timestamp)
                    }.font(.caption.monospacedDigit().weight(.medium))
                }
            }
            .shadow(color: .black.opacity(0.85), radius: 4)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    private struct VolumeSlider: UIViewRepresentable {
        func makeUIView(context: Context) -> MPVolumeView {
            MPVolumeView()
        }
        func updateUIView(_ uiView: MPVolumeView, context: Context) {}
    }

    private struct ScreenReader: UIViewRepresentable {
        let update: @MainActor (UIScreen?) -> Void
        func makeUIView(context: Context) -> UIView { UIView() }
        func updateUIView(_ view: UIView, context: Context) {
            Task { @MainActor in
                if let screen = view.window?.windowScene?.screen { update(screen) }
            }
        }
    }

    /// Only a completed drag commits a seek. VoiceOver has a separate path.
    private struct PlaybackSlider: UIViewRepresentable {
        let value: Double
        let duration: Double
        let preview: (Double?) -> Void
        let commit: (Double) -> Void

        final class Control: UISlider {
            var preview: ((Double?) -> Void)?
            var commit: ((Double) -> Void)?
            private var dragging = false

            func setup() {
                accessibilityIdentifier = "playback.timeline"
                tintColor = .white
                setContentHuggingPriority(.defaultLow, for: .horizontal)
                addTarget(self, action: #selector(start), for: .touchDown)
                addTarget(self, action: #selector(change), for: .valueChanged)
                addTarget(self, action: #selector(finish), for: [.touchUpInside, .touchUpOutside])
                addTarget(self, action: #selector(cancel), for: .touchCancel)
            }

            @objc private func start() {
                dragging = true
                preview?(Double(value))
            }

            @objc private func change() {
                if dragging {
                    preview?(Double(value))
                } else {
                    // Accessibility increments do not have a touch-up event.
                    commit?(Double(value))
                }
            }

            @objc private func finish() {
                guard dragging else { return }
                let target = Double(value)
                cancel()
                commit?(target)
            }

            @objc private func cancel() {
                guard dragging else { return }
                dragging = false
                preview?(nil)
            }

            override func cancelTracking(with event: UIEvent?) {
                super.cancelTracking(with: event)
                cancel()
            }

            func update(_ seconds: Double, duration: Double) {
                guard !isTracking else { return }
                maximumValue = Float(duration)
                value = Float(seconds)
            }
        }

        func makeUIView(context: Context) -> Control {
            let slider = Control()
            slider.setup()
            return slider
        }

        func updateUIView(_ slider: Control, context: Context) {
            slider.preview = preview
            slider.commit = commit
            slider.update(value, duration: duration)
        }

        static func dismantleUIView(_ slider: Control, coordinator: ()) {
            slider.preview = nil
            slider.commit = nil
        }
    }
#endif
