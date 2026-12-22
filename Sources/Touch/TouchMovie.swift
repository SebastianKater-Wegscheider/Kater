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
    @State private var visible = true
    @State private var settings = false
    @State private var interaction = 0

    var body: some View {
        GeometryReader { area in
            let wide = area.size.width > area.size.height
            let show = !wide || visible || voiceOver || playback.paused || !playback.ready
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    if !wide { header }
                    video
                        .frame(maxWidth: .infinity, maxHeight: wide ? .infinity : area.size.width * 9 / 16)
                        .overlay(alignment: .bottom) {
                            if let text = playback.displayedCaption, !text.isEmpty {
                                Text(verbatim: text).font(.body.bold()).multilineTextAlignment(.center)
                                    .padding(4).background(Color.black.opacity(0.85)).cornerRadius(4)
                                    .padding(.horizontal, 8).padding(.bottom, wide && show ? 110 : 6)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { visible.toggle(); interaction += 1 }
                    if !wide {
                        ScrollView { controls }
                    }
                }
                if wide && show {
                    VStack(spacing: 0) {
                        header.background(Color.black.opacity(0.78))
                        Spacer(minLength: 0)
                        if playback.ready {
                            controls.background(Color.black.opacity(0.8))
                        } else {
                            ScrollView { controls }.background(Color.black.opacity(0.8))
                        }
                    }
                }
            }
        }
        .foregroundColor(.white)
        .preferredColorScheme(.dark)
        .statusBar(hidden: !visible)
        .interactiveDismissDisabled()
        .onChange(of: playback.ready) { _ in interaction += 1 }
        .onChange(of: playback.paused) { _ in visible = true; interaction += 1 }
        .task(id: interaction) {
            guard playback.ready, !playback.paused, !voiceOver else { return }
            do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
            visible = false
        }
        .sheet(isPresented: $settings) { TouchMovieOptions().touchReviewSize() }
    }

    @ViewBuilder private var video: some View {
        if let mpv = playback.mpv { mpv.video(fill: false) }
        else { TouchVideo(player: playback.player) }
    }

    private var header: some View {
        HStack {
            TouchIcon(name: "chevron.down", label: "Close") { playback.stop() }
            Text(verbatim: playback.displayedChannel?.name ?? playback.choice?.title ?? "")
                .font(.headline).lineLimit(1).frame(maxWidth: .infinity)
            TouchIcon(name: "ellipsis.circle", label: "Playback") { settings = true }.disabled(!playback.ready)
        }.padding(.horizontal, 6)
    }

    @ViewBuilder private var controls: some View {
        if let choice = playback.versionChoice {
            ForEach(choice.versions) { version in
                Button(version.name ?? version.container) { playback.chooseVersion(version, at: choice.position) }
                    .disabled(version.route == nil).frame(minHeight: 44)
            }
        } else if let choice = playback.audioChoice {
            ForEach(choice.tracks) { track in
                Button(track.label) { playback.chooseAudio(track) }.frame(minHeight: 44)
            }
        } else if let issue = playback.issue {
            VStack {
                Text(verbatim: touchMessage(issue))
                Button("Retry") { playback.retry() }.buttonStyle(.borderedProminent)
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
                if let marker = playback.skipMarker {
                    Button("Skip") { playback.skip(marker) }.frame(minHeight: 44)
                } else if playback.canPlayNext {
                    Button("Next Episode") { playback.playNextNow() }.frame(minHeight: 44)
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

private struct TouchMovieOptions: View {
    @EnvironmentObject private var playback: Playback
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                if let ticket = playback.ticket {
                    Section("Audio") {
                        ForEach(ticket.audio) { track in
                            option(track.label, selected: ticket.audioIndex == track.id) {
                                playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                            }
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
                            ForEach(ticket.versions) { version in
                                option(version.name ?? version.container, selected: ticket.mediaSource == version.id) {
                                    playback.chooseVersion(version, at: playback.position)
                                }.disabled(version.route == nil)
                            }
                        }
                    }
                    TouchRate(speed: Float(playback.speed), change: { playback.setSpeed($0) })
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
            ForEach([0.75, 1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { rate in
                Text(verbatim: rate.formatted(.number.locale(Languages.current)) + "×").tag(rate)
            }
        }
    }
}
