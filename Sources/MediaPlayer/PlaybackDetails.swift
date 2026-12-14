import AVKit
import MediaCore
import SwiftUI

extension MediaSegment {
    var skipLabel: LocalizedStringKey {
        switch kind {
        case "Intro": "Skip Intro"
        case "Recap": "Skip Recap"
        case "Preview": "Skip Preview"
        default: "Skip Credits"
        }
    }
}

extension PlaybackReport.Route {
    fileprivate var descriptionKey: LocalizedStringKey {
        switch self {
        case .direct: "Direct Play"
        case .remux: "Repackaged · original video and audio"
        case .audioOnly: "Original video · converted audio"
        case .transcode: "Video conversion requested"
        case .live: "Live stream"
        case .transport: "MPEG-TS · MPV"
        case .relay: "MPEG-TS · local repackaging"
        default: "Opening…"
        }
    }
}

extension PlaybackVersion {
    fileprivate var videoLabel: String {
        var fields: [String] = []
        if let w = video?.Width, let h = video?.Height { fields.append("\(w) × \(h)") }
        if let codec = video?.Codec { fields.append(codec.uppercased()) }
        if let fps = video?.AverageFrameRate, fps > 0 {
            fields.append(fps.formatted(.number.precision(.fractionLength(0...3))) + " fps")
        }
        if let range = video?.VideoRangeType, range != "Unknown" { fields.append(range) }
        return fields.joined(separator: " · ")
    }

    fileprivate var label: String {
        var parts = [name, container.uppercased(), videoLabel, duration?.timestamp].compactMap { $0 }
        let languages = audio.compactMap { track in
            [track.Language, track.Codec].compactMap { $0?.uppercased() }.joined(separator: " ")
        }
        parts += languages.prefix(3)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct VersionButtons: View {
    @Environment(Playback.self) private var playback
    let versions: [PlaybackVersion]
    let close: () -> Void
    var body: some View {
        ForEach(versions) { version in
            let current = playback.ticket?.version
            let active = current?.id == version.id
            let seconds = playback.versionChoice?.position ?? playback.position
            let same = current?.sameTimeline(as: version) ?? false
            let label = version.label
            if !active && !same && seconds > 0 && version.route != nil {
                Menu(label) {
                    Button("Play from Beginning") { choose(version, 0) }
                    if let duration = version.duration, duration > seconds {
                        Button("Resume at \(seconds.timestamp)") { choose(version, seconds) }
                    }
                }
            } else {
                Button {
                    choose(version, same ? seconds : 0)
                } label: {
                    VStack(alignment: .leading) {
                        if active { Label(label, systemImage: "checkmark") } else { Text(label) }
                        if let route = version.route {
                            Text(route.descriptionKey).font(.caption)
                        } else {
                            Text("Unavailable with current settings").font(.caption)
                        }
                    }
                }.disabled(active || version.route == nil)
            }
        }
    }

    private func choose(_ version: PlaybackVersion, _ time: Double) {
        close()
        playback.chooseVersion(version, at: time)
    }
}

/// On-screen diagnostics only. The separately shareable report retains its strict allowlist.
struct PlaybackDetails: View {
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Requested playback") {
                    if let ticket = playback.ticket {
                        LabeledContent("Player", value: ticket.engine.rawValue)
                        Text(ticket.route.descriptionKey)
                        if let mpv = playback.mpv {
                            if let decoder = mpv.hardwareDecoder { LabeledContent("Video decoder", value: decoder) }
                            LabeledContent("Buffered", value: mpv.buffered.formatted(.number.precision(.fractionLength(1))) + " s")
                        }
                        if let version = ticket.version {
                            if let name = version.name, !name.isEmpty {
                                LabeledContent("Version", value: name)
                            }
                            if !version.container.isEmpty {
                                LabeledContent("Container", value: version.container.uppercased())
                            }
                            LabeledContent("Source video", value: version.videoLabel)
                            if let rate = version.bitrate, rate > 0 {
                                LabeledContent(
                                    "Source bitrate",
                                    value: (Double(rate) / 1e6).formatted(.number.precision(.fractionLength(1)))
                                        + " Mbit/s")
                            }
                        }
                        if let track = ticket.audio.first(where: { $0.id == ticket.audioIndex }) {
                            let codec = track.Codec?.uppercased() ?? ""
                            let label =
                                codec.isEmpty || track.label.localizedCaseInsensitiveContains(codec)
                                ? track.label : track.label + " · " + codec
                            LabeledContent("Source audio", value: label)
                        }
                        if let track = ticket.captions.first(where: { $0.id == ticket.captionIndex }) {
                            LabeledContent("Subtitles", value: track.label)
                        }
                    } else if playback.choice?.isLive == true {
                        LabeledContent("Player", value: playback.mpv == nil ? "AVPlayer" : "MPV")
                        Text(playback.liveRoute.descriptionKey)
                        if let mpv = playback.mpv {
                            if let decoder = mpv.hardwareDecoder { LabeledContent("Video decoder", value: decoder) }
                            LabeledContent("Buffered", value: mpv.buffered.formatted(.number.precision(.fractionLength(1))) + " s")
                        }
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let item = playback.player.currentItem {
                            let now = item.currentTime()
                            if let range = item.loadedTimeRanges.map(\.timeRangeValue).first(where: {
                                $0.containsTime(now)
                            }) {
                                LabeledContent(
                                    "Buffered",
                                    value: max(0, range.end.seconds - now.seconds).formatted(
                                        .number.precision(.fractionLength(1))) + " s")
                            }
                            if let events = item.accessLog()?.events, !events.isEmpty,
                                events.allSatisfy({ $0.numberOfDroppedVideoFrames >= 0 })
                            {
                                LabeledContent(
                                    "Dropped frames",
                                    value: String(events.reduce(0) { $0 + $1.numberOfDroppedVideoFrames }))
                            }
                        }
                    }.monospacedDigit()
                }
                if let versions = playback.ticket?.versions, versions.count > 1 {
                    Section("Versions") {
                        VersionButtons(versions: versions) { dismiss() }
                    }
                }
                if playback.supportsTiming {
                    Section("Subtitle timing") {
                        HStack {
                            Button {
                                playback.subtitleDelayMS -= 100
                            } label: {
                                Label("Earlier", systemImage: "minus.circle")
                            }.disabled(playback.subtitleDelayMS <= -10000)
                            Spacer()
                            Text(verbatim: "\(playback.subtitleDelayMS) ms").monospacedDigit()
                            Spacer()
                            Button {
                                playback.subtitleDelayMS += 100
                            } label: {
                                Label("Later", systemImage: "plus.circle")
                            }.disabled(playback.subtitleDelayMS >= 10000)
                        }.buttonStyle(.bordered)
                        Button("Reset timing") { playback.subtitleDelayMS = 0 }
                    }
                }
                if let chapters = playback.scenes?.chapters, !chapters.isEmpty {
                    Section("Chapters") {
                        ForEach(chapters) { chapter in
                            Button {
                                dismiss()
                                playback.seek(to: chapter.seconds)
                            } label: {
                                HStack {
                                    Text(chapter.seconds.timestamp).monospacedDigit()
                                    if let name = chapter.name { Text(name) }
                                    if playback.scenes?.chapter(at: playback.position)?.id == chapter.id {
                                        Image(systemName: "play.fill")
                                    }
                                }
                            }
                        }
                    }
                }
                #if !os(iOS)
                    Button("Done") { dismiss() }
                #endif
            }
            .navigationTitle("Playback Info")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
        }
        #if os(macOS)
            .frame(width: 520, height: 510)
        #endif
        .onChange(of: playback.startedAt) { _, _ in dismiss() }
        .onChange(of: playback.ready) { _, ready in if !ready { dismiss() } }
    }
}

struct ScrubPreview: View {
    @Environment(Playback.self) private var playback
    let seconds: Double
    @State private var bitmap: CGImage?
    @State private var loaded: Scenes.Preview?
    var body: some View {
        let target = playback.scenes?.preview(at: seconds)
        VStack(spacing: 4) {
            if let bitmap, let target, target == loaded {
                Image(decorative: bitmap, scale: 1)
                    .resizable().scaledToFit().frame(width: 156, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            if let title = playback.scenes?.chapter(at: seconds)?.name {
                Text(title).font(.caption).lineLimit(1)
            }
            Text(seconds.timestamp).font(.callout.monospacedDigit().bold())
        }
        .padding(8).background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 14))
        .allowsHitTesting(false)
        .task(id: target) {
            guard target != nil, let images = playback.sceneImages else { return }
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled else { return }
            let image = await images.image(at: seconds)
            guard !Task.isCancelled else { return }
            bitmap = image
            loaded = target
        }
    }
}

struct LiveSeekButtons: View {
    @Environment(Playback.self) private var playback
    var body: some View {
        if let range = playback.liveWindow, playback.choice?.isLive == true {
            if playback.programmeStart != nil {
                Button {
                    playback.restartProgramme()
                } label: {
                    Label("From the beginning", systemImage: "backward.end")
                }
            }
            if playback.position - range.lowerBound >= 10 {
                Button {
                    playback.seekLive(back: 10)
                } label: {
                    Label("Back 10 seconds", systemImage: "gobackward.10")
                }
            }
            if range.upperBound - playback.position > 5 || playback.paused {
                Button {
                    playback.seekLive(back: nil)
                } label: {
                    Label("Back to Live", systemImage: "dot.radiowaves.left.and.right")
                }
            }
        }
    }
}

#if !os(iOS)
    /// MPV supplies a video surface, while AVKit supplies its own transport.
    private struct FileTimeBar: View {
        @Environment(Playback.self) private var playback
        @State private var draft: Double?
        let duration: Double
        let interact: () -> Void
        var body: some View {
            let time = max(0, min(draft ?? playback.seekPreview ?? playback.position, duration))
            HStack {
                Text(time.timestamp)
                #if os(macOS)
                    Slider(value: Binding(get: { time }, set: { draft = $0; interact() }), in: 0...duration) { editing in
                        if !editing, let draft {
                            playback.seek(to: draft)
                            self.draft = nil
                        }
                    }
                    .accessibilityLabel("Playback position")
                    .overlay(alignment: .bottom) {
                        if let draft { ScrubPreview(seconds: draft).offset(y: -44) }
                    }
                #else
                    ProgressView(value: time, total: duration).tint(.white)
                        .accessibilityLabel("Playback position")
                #endif
                Text("−" + (duration - time).timestamp)
            }
            .font(.callout.monospacedDigit())
        }
    }

    struct FileTransport: View {
        @Environment(Playback.self) private var playback
        let interact: () -> Void

        var body: some View {
            VStack(spacing: 10) {
                if let duration = playback.ticket?.item.duration, duration > 0 {
                    FileTimeBar(duration: duration, interact: interact)
                }
                HStack(spacing: 20) {
                    Button { playback.seek(-10); interact() } label: {
                        Label("Back 10 seconds", systemImage: "gobackward.10")
                    }
                    Button { playback.toggle(); interact() } label: {
                        Label(playback.paused ? "Play" : "Pause", systemImage: playback.paused ? "play.fill" : "pause.fill")
                    }.accessibilityIdentifier("playback.toggle")
                    Button { playback.seek(10); interact() } label: {
                        Label("Forward 10 seconds", systemImage: "goforward.10")
                    }
                }.buttonStyle(.glass).labelStyle(.iconOnly).controlSize(.large)
            }
            .foregroundStyle(.white).padding(14)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 1000)
            #if os(tvOS)
                .focusSection()
            #endif
        }
    }
#endif
