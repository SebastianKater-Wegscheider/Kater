// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import MediaCore
import SwiftUI

private final class TouchSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct TouchVideo: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> TouchSurface {
        let surface = TouchSurface()
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        return surface
    }

    func updateUIView(_ surface: TouchSurface, context: Context) {
        if surface.playerLayer.player !== player { surface.playerLayer.player = player }
    }

    static func dismantleUIView(_ surface: TouchSurface, coordinator: ()) {
        surface.playerLayer.player = nil
    }
}

struct TouchMovie: View {
    @EnvironmentObject private var playback: Playback
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.verticalSizeClass) private var sizeClass
    private var wideScreen: Bool { sizeClass == .compact }
    @StateObject private var picture = MobilePicture()
    @AppStorage("caption.position") private var captionPosition = "bottom"
    @State private var fill = false
    @State private var visible = true
    @State private var panel: TouchPanel?
    @GestureState private var holding = false
    @State private var locked = false
    @State private var screen: UIScreen?
    @State private var brightness: CGFloat?
    @State private var interaction = 0

    var body: some View {
        GeometryReader { area in
            let wide = area.size.width > area.size.height
            let show = !locked && (!wide || visible || voiceOver || playback.paused || !playback.ready)
            let top = captionPosition == "top"
            ZStack {
                Color.black.ignoresSafeArea()
                if let next = playback.nextEpisode {
                    ScrollView {
                        TouchNext(film: next, credits: false)
                            .frame(minHeight: area.size.height)
                    }
                } else {
                    VStack(spacing: 0) {
                        if !wide && !locked { header }
                        videoArea
                            .frame(maxWidth: .infinity, maxHeight: wide ? .infinity : area.size.width * 9 / 16)
                            .clipped()
                            .overlay(alignment: top ? .top : .bottom) {
                                if let text = playback.displayedCaption, !text.isEmpty {
                                    StyledCaption(text: text)
                                        .padding(.horizontal, 8)
                                        .padding(.top, top && wide && show ? 50 : 6)
                                        .padding(.bottom, wide && show ? 116 : captionPosition == "raised" ? 32 : 6)
                                }
                            }
                            .overlay { gestures(wide: wide) }
                        if !wide && !locked {
                            ScrollView { controls }
                        }
                    }
                    if locked {
                        VStack {
                            HStack {
                                Spacer()
                                TouchIcon(name: "lock.open", label: "Unlock Controls") { unlock() }
                                    .background(Color.black.opacity(0.82), in: Circle())
                            }
                            Spacer()
                        }.padding(8)
                    } else if wide && show {
                        VStack(spacing: 0) {
                            header.background(Color.black.opacity(0.78))
                            Spacer(minLength: 0)
                            if playback.ready && playback.creditsNext == nil && playback.multiviewIssue == nil
                                && playback.fallback == nil {
                                controls.background(Color.black.opacity(0.8))
                            } else {
                                ScrollView { controls }.background(Color.black.opacity(0.8))
                            }
                        }
                    } else if wide && (playback.creditsNext != nil || playback.skipMarker != nil) {
                        VStack {
                            Spacer()
                            advancement.padding(6).background(Color.black.opacity(0.8))
                        }
                    }
                }
            }
        }
        .foregroundColor(.white)
        .preferredColorScheme(.dark)
        .statusBar(hidden: wideScreen && !visible)
        .interactiveDismissDisabled()
        .accessibilityAction(.escape) {
            if locked { unlock() } else { playback.leavePlayer() }
        }
        .onChange(of: wideScreen) { _ in visible = true; interaction += 1 }
        .onChange(of: holding) { playback.holdForDoubleSpeed($0 && !locked) }
        .onChange(of: playback.ready) { ready in
            if !ready { locked = false }
            interaction += 1
        }
        .onChange(of: playback.paused) { _ in visible = true; interaction += 1 }
        .task(id: interaction) {
            guard playback.ready, !playback.paused, !voiceOver else { return }
            do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
            visible = false
        }
        .onChange(of: playback.nextEpisode?.id) { _ in panel = nil }
        .onChange(of: playback.startedAt) { _ in
            panel = nil
            visible = true
            locked = false
            interaction += 1
        }
        .sheet(item: $panel) { item in
            switch item {
            case .settings: TouchMovieOptions(fill: $fill).touchReviewSize()
            case .info: PlaybackDetails()
            case .browse: PlayerBrowser()
            case .queue: ViewingSheet(panel: .queue)
            }
        }
    }

    private func unlock() {
        locked = false
        visible = true
        interaction += 1
    }

    private func gestures(wide: Bool) -> some View {
        GeometryReader { area in
            HStack(spacing: 0) {
                ForEach(-1...1, id: \.self) { side in
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if playback.ticket != nil && side != 0 { playback.seek(Double(side * 10)) }
                            else { fill.toggle() }
                            interaction += 1
                        }
                        .onTapGesture {
                            if wide { visible.toggle(); interaction += 1 }
                        }
                }
            }
            .background(PlayerSceneReader { if screen !== $0.screen { screen = $0.screen } })
            .simultaneousGesture(MagnificationGesture().onEnded { fill = $0 > 1 })
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).sequenced(before: DragGesture(minimumDistance: 0))
                .updating($holding) { value, state, _ in
                    if case .second(true, _) = value { state = true }
                })
            .simultaneousGesture(DragGesture(minimumDistance: 18).onChanged { drag in
                guard let screen, drag.startLocation.x < area.size.width * 0.2,
                      abs(drag.translation.height) > abs(drag.translation.width) else { return }
                if brightness == nil { brightness = screen.brightness }
                let delta = drag.translation.height / max(1, area.size.height)
                screen.brightness = min(1, max(0.03, (brightness ?? screen.brightness) - delta))
            }.onEnded { drag in
                brightness = nil
                guard playback.canStep, !voiceOver,
                      let direction = ChannelSwipe(startX: drag.startLocation.x, width: area.size.width,
                          horizontal: drag.translation.width, vertical: drag.translation.height) else { return }
                playback.step(forward: direction == .next, in: library)
                visible = true
                interaction += 1
            })
            .accessibilityHidden(true)
            if holding && playback.ticket != nil {
                Text(verbatim: "2×").padding(8).background(Color.black.opacity(0.8))
            }
        }.allowsHitTesting(!locked)
    }

    @ViewBuilder private var videoArea: some View {
        if let second = playback.secondPlayer {
            HStack(spacing: 2) {
                MobileVideo(picture: picture, fill: false)
                    .overlay(Rectangle().stroke(playback.secondAudio ? Color.clear : .accentColor, lineWidth: 3))
                TouchVideo(player: second)
                    .overlay(Rectangle().stroke(playback.secondAudio ? Color.accentColor : .clear, lineWidth: 3))
            }
        } else if let mpv = playback.mpv { mpv.video(fill: fill) }
        else { MobileVideo(picture: picture, fill: fill) }
    }

    @ViewBuilder private var advancement: some View {
        if let marker = playback.skipMarker {
            Button(marker.skipLabel) { playback.skip(marker) }.frame(minHeight: 44)
        } else if let next = playback.creditsNext, !playback.run.cancelled {
            TouchNext(film: next, credits: true)
        } else if playback.canPlayNext {
            Button("Next Episode") { playback.playNextNow() }.frame(minHeight: 44)
        }
    }

    private var header: some View {
        HStack {
            TouchIcon(name: "chevron.down", label: "Close") { playback.leavePlayer() }
            Text(verbatim: playback.displayedChannel?.name ?? playback.choice?.title ?? "")
                .font(.headline).lineLimit(1).frame(maxWidth: .infinity)
            PlayerMenu(
                panel: $panel, locked: $locked, playback: playback, library: library, picture: picture,
                ready: playback.ready, live: playback.choice?.isLive == true,
                hasPrevious: playback.previousChannelID != nil, hasTicket: playback.ticket != nil,
                episode: playback.ticket?.item.isEpisode == true,
                canStartPiP: playback.mpv?.canStartPiP ?? picture.possible)
        }.padding(.horizontal, 6)
    }

    // The compact player publishes progress frequently. Only the available
    // actions need to refresh an open menu, not every playback tick.
    private struct PlayerMenu: View {
        @Binding var panel: TouchPanel?
        @Binding var locked: Bool
        let playback: Playback
        let library: Library
        let picture: MobilePicture
        let ready: Bool
        let live: Bool
        let hasPrevious: Bool
        let hasTicket: Bool
        let episode: Bool
        let canStartPiP: Bool

        var body: some View {
            Menu {
                Button("Playback") { panel = .settings }
                Button("Lock Controls") { locked = true }
                Button("Playback Info") { panel = .info }
                if live {
                    Button("Channels") { panel = .browse }
                    if hasPrevious {
                        Button("Last Channel") { playback.returnToPrevious(in: library) }
                    }
                } else if hasTicket {
                    if episode { Button("Episodes") { panel = .browse } }
                    Button("Play Queue") { panel = .queue }
                }
                if canStartPiP {
                    Button("Picture in Picture") {
                        if let mpv = playback.mpv { mpv.startPiP() } else { picture.begin() }
                    }
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    .font(.title2).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("touch.options").disabled(!ready)
        }
    }

    @ViewBuilder private var controls: some View {
        if let choice = playback.versionChoice {
            VersionButtons(versions: choice.versions, close: {})
        } else if let choice = playback.audioChoice {
            ForEach(choice.tracks) { track in
                Button(track.label) { playback.chooseAudio(track) }.frame(minHeight: 44)
            }
        } else if let issue = playback.issue {
            VStack {
                Text(verbatim: touchMessage(issue))
                Button { playback.retry() } label: {
                    Text("Retry").frame(minWidth: 44, minHeight: 44)
                        .modifier(TouchPlaybackLabel())
                }.buttonStyle(.borderedProminent)
            }.padding()
        } else if playback.ready {
            let live = playback.choice?.isLive == true
            VStack(spacing: 4) {
                if let ticket = playback.ticket, !live {
                    TouchTimeline(position: playback.position, duration: ticket.item.duration) {
                        playback.seek(to: $0)
                        interaction += 1
                    }
                } else if let current = playback.displayedChannel?.current(at: .now) {
                    Text(verbatim: current.title).lineLimit(1)
                }
                HStack {
                    TouchIcon(name: live ? "backward.end.fill" : "gobackward.10",
                              label: live ? "Previous Channel" : "Back 10 Seconds") {
                        if live { playback.step(forward: false, in: library) } else { playback.seek(-10) }
                        interaction += 1
                    }.disabled(live && !playback.canStep)
                    Spacer()
                    TouchIcon(name: playback.paused ? "play.fill" : "pause.fill",
                              label: playback.paused ? "Play" : "Pause") { playback.toggle() }
                        .background(Color.accentColor).clipShape(Circle())
                    Spacer()
                    TouchIcon(name: live ? "forward.end.fill" : "goforward.10",
                              label: live ? "Next Channel" : "Forward 10 Seconds") {
                        if live { playback.step(forward: true, in: library) } else { playback.seek(10) }
                        interaction += 1
                    }.disabled(live && !playback.canStep)
                }
                advancement
                if let message = playback.multiviewIssue ?? playback.fallback {
                    Text(LocalizedStringKey(message)).font(.footnote)
                }
                if !live { FinishTime() }
                if !wideScreen {
                    HStack {
                        Image(systemName: "speaker.fill").accessibilityHidden(true)
                        VolumeSlider(centerTrack: true).frame(height: 44)
                        Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
                    }
                }
            }.padding(.horizontal, 18).padding(.vertical, 6)
        } else { ProgressView().padding() }
    }
}

struct TouchIcon: View {
    let name: String
    let label: LocalizedStringKey
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.title2).frame(width: 48, height: 48).contentShape(Rectangle())
        }.accessibilityLabel(Text(label))
    }
}

struct TouchTimeline: View {
    let position: Double
    let duration: Double
    let seek: (Double) -> Void
    @State private var preview: Double?

    var body: some View {
        if duration.isFinite && duration > 0 {
            let time = preview ?? (position.isFinite ? min(max(position, 0), duration) : 0)
            VStack(spacing: 0) {
                Slider(value: Binding(get: { time }, set: { preview = $0 }), in: 0...duration) { editing in
                    if !editing, let value = preview { seek(value); preview = nil }
                }
                .accessibilityLabel(Text("Position"))
                .accessibilityValue(Text(verbatim: touchTime(time)))
                .accessibilityAdjustableAction { direction in
                    seek(min(max(time + (direction == .increment ? 10 : -10), 0), duration))
                }
                HStack {
                    Text(verbatim: touchTime(time))
                    Spacer()
                    Text(verbatim: touchTime(duration))
                }.font(.caption.monospacedDigit())
            }
        }
    }
}

private enum TouchPanel: String, Identifiable {
    case settings, info, browse, queue
    var id: String { rawValue }
}

private struct TouchNext: View {
    @EnvironmentObject private var playback: Playback
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let film: Film
    let credits: Bool

    var body: some View {
        let automatic = ViewingPreferences.autoplayEnabled && !playback.run.cancelled
            && !playback.confirmNext && !playback.stopAfterItem && !voiceOver
        let running = automatic && phase == .active && (!credits || !playback.paused)
        let remaining = playback.run.remaining ?? playback.countdownSeconds
        VStack(spacing: 8) {
            if !credits {
                Text("Up Next").font(.headline)
                Text(verbatim: film.name).font(.title2.bold()).lineLimit(2)
                Text(verbatim: film.subtitle).lineLimit(2)
            }
            Button {
                playback.advance()
            } label: {
                let manual: LocalizedStringKey = film.isEpisode ? "Play Next Episode" : "Play Next"
                Text(automatic && remaining > 0 ? "Play Next in \(remaining)" : manual)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .modifier(TouchPlaybackLabel())
            }.buttonStyle(.borderedProminent).accessibilityIdentifier("next.play")
            if automatic {
                Button("Cancel Autoplay") { playback.cancelAutoplay() }.frame(minHeight: 44)
            }
            if !credits { Button("Close") { playback.stop() }.frame(minHeight: 44) }
        }
        .padding(.horizontal, 12)
        .task(id: running ? film.id : nil) {
            guard running else { return }
            if remaining == 0 && !credits { playback.tickAutoplay(for: film.id); return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                playback.tickAutoplay(for: film.id)
                if playback.run.remaining == 0 { return }
            }
        }
    }
}

private struct TouchMovieOptions: View {
    @Binding var fill: Bool
    @EnvironmentObject private var playback: Playback
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    Toggle("Fill Screen", isOn: $fill)
                    VolumeSlider(centerTrack: true).frame(minHeight: 44)
                    HStack {
                        Text("AirPlay")
                        Spacer()
                        VideoRoutes().frame(width: 44, height: 44)
                    }
                    NavigationLink("Playback Settings") { PlaybackSettings() }
                    ReportButton()
                }
                if let ticket = playback.ticket {
                    Section("Audio") {
                        ForEach(ticket.audio) { track in
                            option(track.label, selected: ticket.audioIndex == track.id) {
                                playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                            }.disabled(!ticket.playsOriginalAudio(track) && !ViewingPreferences.policy.allowsConversion)
                        }
                    }
                    Section("Subtitles") {
                        option(Languages.current.label("Off"), selected: ticket.captionIndex == -1) {
                            playback.changeTracks(audio: ticket.audioIndex, captions: -1)
                        }
                        ForEach(ticket.captions) { track in
                            option(track.label, selected: ticket.captionIndex == track.id) {
                                playback.changeTracks(audio: ticket.audioIndex, captions: track.id)
                            }
                        }
                        if playback.supportsTiming {
                            Stepper(value: Binding(get: { playback.subtitleDelayMS },
                                                   set: { playback.setSubtitleDelay($0) }), in: -10000...10000, step: 100) {
                                Text(verbatim: "\(playback.subtitleDelayMS) ms")
                            }
                        }
                    }
                    if ticket.versions.count > 1 {
                        Section("Version") {
                            VersionButtons(versions: ticket.versions) { dismiss() }
                        }
                    }
                    TouchRate(speed: Float(playback.speed), change: { playback.setSpeed($0) })
                }
                if playback.canAdjustLiveAudio {
                    Section("Audio timing") {
                        Stepper(value: Binding(get: { playback.audioDelayMS }, set: playback.setAudioDelay),
                                in: -LiveTiming.limit...LiveTiming.limit, step: LiveTiming.step) {
                            Text(verbatim: "\(playback.audioDelayMS) ms")
                        }
                        Button("Reset timing") { playback.setAudioDelay(0) }
                    }
                }
                if playback.liveWindow != nil {
                    Button("Go Live") { playback.seekLive(back: nil); dismiss() }
                    Button("Back 10 Seconds") { playback.seekLive(back: 10); dismiss() }
                    if playback.programmeStart != nil {
                        Button("Restart Programme") { playback.restartProgramme(); dismiss() }
                    }
                }
                Section("Sleep Timer") {
                    ForEach([15, 30, 60], id: \.self) { time in
                        Button("\(time) min") { playback.setSleepTimer(minutes: time); dismiss() }
                    }
                    if let item = playback.ticket?.item {
                        Button(item.isEpisode ? "End of Episode" : "End of Movie") {
                            playback.setSleepTimer(atEnd: true)
                            dismiss()
                        }
                    }
                    Button("Off") { playback.setSleepTimer(); dismiss() }
                }
            }
            .navigationTitle("Playback").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }.navigationViewStyle(.stack)
    }

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            if !selected { action() }
            dismiss()
        } label: {
            HStack {
                Text(verbatim: title)
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }.frame(minHeight: 44)
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TouchRate: View {
    let speed: Float
    let change: @MainActor @Sendable (Float) -> Void
    var body: some View {
        Picker("Playback Speed", selection: Binding(get: { speed }, set: change)) {
            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { rate in
                Text(verbatim: rate.formatted(.number.locale(Languages.current)) + "×").tag(rate)
            }
        }
    }
}
