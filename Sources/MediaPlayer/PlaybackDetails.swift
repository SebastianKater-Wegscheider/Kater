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
    var descriptionKey: LocalizedStringKey {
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
    var videoLabel: String {
        var fields: [String] = []
        if let w = video?.Width, let h = video?.Height { fields.append("\(w) × \(h)") }
        if let codec = video?.Codec { fields.append(codec.uppercased()) }
        if let fps = video?.AverageFrameRate, fps > 0 {
            fields.append(fps.formatted(.number.precision(.fractionLength(0...3))) + " fps")
        }
        if let range = video?.VideoRangeType, range != "Unknown" { fields.append(range) }
        return fields.joined(separator: " · ")
    }

    var label: String {
        var parts = [name, container.uppercased(), videoLabel, duration?.timestamp].compactMap { $0 }
        let languages = audio.compactMap { track in
            [track.Language, track.Codec].compactMap { $0?.uppercased() }.joined(separator: " ")
        }
        parts += languages.prefix(3)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct VersionButtons: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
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
                            Text(LocalizedStringKey(version.explanation ?? "Unavailable with current settings")).font(.caption)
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
private struct TimingControl: View {
    @Environment(\.locale) private var locale
    let value: Int
    let step: Int
    var limit = 10_000
    var live = false
    let update: (Int) -> Void
    #if os(tvOS)
        @FocusState private var firstStep: Bool
    #endif

    var body: some View {
        #if KATER_IOS15
        VStack(spacing: 10) {
            offset
            earlier
            later
        }.frame(maxWidth: .infinity).buttonStyle(.bordered)
        #else
        ViewThatFits(in: .horizontal) {
            HStack {
                earlier.fixedSize()
                Spacer()
                offset.fixedSize()
                Spacer()
                later.fixedSize()
            }
            VStack(spacing: 10) {
                offset
                earlier
                later
            }.frame(maxWidth: .infinity)
        }.buttonStyle(.bordered)
        #endif
    }

    private var offset: some View {
        let seconds = (Double(value) / 1000).formatted(.number.locale(locale).precision(.fractionLength(2)))
        return Text(verbatim: live && abs(value) >= 1000 ? "\(seconds) s" : "\(value) ms").monospacedDigit()
            .accessibilityLabel("\(value) milliseconds")
            .accessibilityIdentifier("timing.offset")
    }

    private var earlier: some View {
        Button("Earlier") { update(value - step) }.disabled(value <= -limit)
            .accessibilityIdentifier("timing.earlier")
            .accessibilityValue("\(value) milliseconds")
            #if os(tvOS)
                .focused($firstStep)
                .onAppear { if live && value > -limit { firstStep = true } }
            #endif
    }

    private var later: some View {
        Button("Later") { update(value + step) }.disabled(value >= limit)
            .accessibilityIdentifier("timing.later")
            .accessibilityValue("\(value) milliseconds")
    }
}

#if !KATER_IOS15
struct LiveTimingAction: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    @Binding var presented: Bool

    var body: some View {
        if playback.canAdjustLiveAudio {
            Button { presented = true } label: { Label("Audio timing", systemImage: "waveform") }
                .accessibilityIdentifier("live.timing")
        }
    }
}

/// Keep the action on the player so the viewer can compare the picture with
/// the sound after each step without closing a full-screen tvOS sheet.
struct LiveTimingPanel: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    @Binding var presented: Bool

    var body: some View {
        ViewThatFits(in: .vertical) {
            controls.fixedSize(horizontal: false, vertical: true)
            ScrollView { controls }
        }
        #if os(tvOS)
            .frame(maxWidth: 820)
            .focusSection()
        #else
            .frame(maxWidth: 410)
        #endif
        // Leave focused button labels to tvOS so they darken on a light focus fill.
        .environment(\.colorScheme, .dark)
        .background(.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 24))
        .padding()
        .accessibilityAction(.escape) { presented = false }
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Audio timing").font(.headline).accessibilityAddTraits(.isHeader)
                    if case .channel(let channel, _) = playback.choice {
                        Text(verbatim: channel.name).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                    }
                }
                Spacer()
                Button("Done") { presented = false }
                    .accessibilityIdentifier("timing.done")
            }
            TimingControl(value: playback.audioDelayMS, step: LiveTiming.step, limit: LiveTiming.limit, live: true,
                update: playback.setAudioDelay)
            Text("Sound too early? Choose Later.").font(.footnote).foregroundStyle(.white.opacity(0.8))
            ViewThatFits(in: .horizontal) {
                HStack {
                    secondEarlier.fixedSize()
                    Spacer()
                    reset.fixedSize()
                    Spacer()
                    secondLater.fixedSize()
                }
                VStack(spacing: 10) {
                    HStack { secondEarlier; secondLater }
                    reset
                }
            }
        }
        .buttonStyle(.bordered)
        .padding()
    }

    private var secondEarlier: some View {
        Button { playback.setAudioDelay(playback.audioDelayMS - LiveTiming.largeStep) } label: {
            Text(verbatim: "−1 s")
        }
        .disabled(playback.audioDelayMS <= -LiveTiming.limit)
        .accessibilityLabel("One second earlier")
        .accessibilityValue("\(playback.audioDelayMS) milliseconds")
        .accessibilityIdentifier("timing.secondEarlier")
    }

    private var secondLater: some View {
        Button { playback.setAudioDelay(playback.audioDelayMS + LiveTiming.largeStep) } label: {
            Text(verbatim: "+1 s")
        }
        .disabled(playback.audioDelayMS >= LiveTiming.limit)
        .accessibilityLabel("One second later")
        .accessibilityValue("\(playback.audioDelayMS) milliseconds")
        .accessibilityIdentifier("timing.secondLater")
    }

    private var reset: some View {
        Button("Reset") { playback.setAudioDelay(0) }
            .disabled(playback.audioDelayMS == 0)
            .accessibilityIdentifier("timing.reset")
    }
}

#endif
private struct LiveTimingInfo: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif

    var body: some View {
        Section("Audio timing") {
            if let mpv = playback.mpv {
                let timing = mpv.liveTiming
                Group {
                    LabeledContent("Channel offset", value: "\(playback.audioDelayMS) ms")
                    LabeledContent("A/V drift", value: timing.driftMS.map { "\($0) ms" } ?? "—")
                    LabeledContent("Presentation delay", value: timing.presentationDelayMS.map { "\($0) ms" } ?? "—")
                    LabeledContent("Automatic compensation", value: "\(timing.automaticMS) ms")
                    if let frames = timing.frames {
                        LabeledContent("Displayed frames", value: String(frames.displayed))
                        LabeledContent("Dropped frames", value: String(frames.dropped))
                    } else {
                        LabeledContent("Displayed frames") {
                            if !playback.paused && playback.startedAt.duration(to: .now) < .seconds(2) {
                                Text("Measuring…")
                            } else {
                                Text("Unavailable")
                            }
                        }
                    }
                }.monospacedDigit()
                Text("These readings cover local playback. Use More → Audio timing to adjust for a TV or soundbar.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("AVPlayer syncs audio and video automatically. Manual timing is unavailable for this stream.")
                    .font(.callout)
            }
        }
    }
}

struct PlaybackDetails: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if playback.choice?.isLive == true { LiveTimingInfo() }
                Section("Requested playback") {
                    if let ticket = playback.ticket {
                        LabeledContent("Player", value: ticket.engine.rawValue)
                        Text(ticket.route.descriptionKey)
                        if let detail = ticket.route.explanation { Text(LocalizedStringKey(detail)).font(.callout) }
                        if let recovery = playback.recovery { Text(LocalizedStringKey(recovery.rawValue)).font(.callout) }
                        if let reason = ticket.version?.explanation { Text(LocalizedStringKey(reason)).font(.callout) }
                        ForEach(ticket.compatibleAudio) { track in
                            Button("Use Original Audio · \(track.label)") {
                                playback.changeTracks(audio: track.id, captions: ticket.captionIndex)
                                dismiss()
                            }
                        }
                        ForEach(ticket.equivalentOriginals) { version in
                            Button("Switch Without Conversion · \(version.label)") {
                                playback.chooseVersion(version, at: playback.position)
                                dismiss()
                            }
                        }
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
                        if playback.usingDownloadedSubtitles, let option = playback.subtitles?.saved?.option {
                            LabeledContent("Subtitles", value: "OpenSubtitles · " + option.language.uppercased())
                        } else if let track = ticket.captions.first(where: { $0.id == ticket.captionIndex }) {
                            LabeledContent("Subtitles", value: track.label)
                        }
                    } else if playback.choice?.isLive == true {
                        LabeledContent("Player", value: playback.mpv == nil ? "AVPlayer" : "MPV")
                        Text(playback.liveRoute.descriptionKey)
                        if let detail = playback.liveRoute.explanation { Text(LocalizedStringKey(detail)).font(.callout) }
                        if let recovery = playback.recovery { Text(LocalizedStringKey(recovery.rawValue)).font(.callout) }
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
                if let ticket = playback.ticket, !ticket.audio.isEmpty {
                    if playback.mpv != nil {
                        Section {
                            Picker("Sound", selection: Binding(get: { playback.sound }, set: playback.setSound)) {
                                ForEach(SoundPreset.allCases, id: \.self) { preset in
                                    Text(LocalizedStringKey(preset.rawValue)).tag(preset)
                                }
                            }
                        } footer: {
                            Text("Dialogue emphasises speech frequencies. Night reduces bass and overall level. Applies to local mpv playback until the profile changes.")
                        }
                        Section("Audio timing") {
                            TimingControl(value: playback.audioDelayMS, step: 50, update: playback.setAudioDelay)
                            Button("Reset audio timing") { playback.setAudioDelay(0) }
                                .disabled(playback.audioDelayMS == 0)
                        }
                    } else if ticket.supportsMPV {
                        Button("Switch to mpv for audio timing") {
                            dismiss()
                            playback.openAudioTiming()
                        }
                    }
                }
                if let (session, title) = playback.traktPlayback, session.linked {
                    Section("Trakt") {
                        TraktRating(session: session, title: title, episode: playback.ticket?.item.episode)
                        session.statusText?.font(.footnote)
                    }
                }
                if let session = playback.subtitles, session.saved != nil {
                    Section("Subtitles") {
                        NavigationLink("Saved subtitle") { SavedSubtitleView(session: session) }
                            .accessibilityIdentifier("playback.savedSubtitle")
                        if session.active != nil { Button("Return to Original Subtitles") { session.useBuiltIn() } }
                    }
                }
                if playback.supportsTiming {
                    Section("Subtitle timing") {
                        TimingControl(value: playback.subtitleDelayMS, step: 100, update: playback.setSubtitleDelay)
                        if !playback.usingDownloadedSubtitles, let ticket = playback.ticket, ticket.captions.contains(where: {
                            $0.id == ticket.captionIndex && $0.IsTextSubtitleStream == true
                        }) {
                            let others = ticket.captions.filter { $0.id != ticket.captionIndex && $0.IsTextSubtitleStream == true }
                            if !others.isEmpty {
                                Menu("Align to reference track") {
                                    ForEach(others) { track in
                                        Button(track.label) { playback.alignCaptions(to: track) }
                                    }
                                }.disabled(playback.aligning)
                                if playback.aligning { ProgressView("Comparing dialogue…") }
                                if let message = playback.alignmentMessage { Text(LocalizedStringKey(message)).font(.footnote) }
                            }
                        }
                        Button("Reset timing") { playback.setSubtitleDelay(0) }
                            .disabled(playback.subtitleDelayMS == 0 && !playback.aligning)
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
        #if KATER_IOS15
        .onChange(of: playback.startedAt) { _ in dismiss() }
        .onChange(of: playback.ready) { ready in if !ready { dismiss() } }
        #else
        .onChange(of: playback.startedAt) { _, _ in dismiss() }
        .onChange(of: playback.ready) { _, ready in if !ready { dismiss() } }
        #endif
    }
}

#if !KATER_IOS15
struct ScrubPreview: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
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
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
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
        #if KATER_IOS15
        @EnvironmentObject private var playback: Playback
        #else
        @Environment(Playback.self) private var playback
        #endif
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

    #if os(tvOS)
        enum TVTransportFocus {
            case tracks, captions, backward, toggle, forward
            var isTrackControl: Bool { self == .tracks || self == .captions }
        }
    #endif

    struct FileTransport: View {
        #if KATER_IOS15
        @EnvironmentObject private var playback: Playback
        #else
        @Environment(Playback.self) private var playback
        #endif
        #if os(tvOS)
        @FocusState.Binding var focus: TVTransportFocus?
        #endif
        let interact: () -> Void

        var body: some View {
            VStack(spacing: 10) {
                if let duration = playback.ticket?.item.duration, duration > 0 {
                    FileTimeBar(duration: duration, interact: interact)
                        .foregroundStyle(.white)
                }
                HStack(spacing: 20) {
                    Button { playback.seek(-10); interact() } label: {
                        Label("Back 10 seconds", systemImage: "gobackward.10")
                    }
                    #if os(tvOS)
                        .focused($focus, equals: .backward)
                    #endif
                    Button { playback.toggle(); interact() } label: {
                        Label(playback.paused ? "Play" : "Pause", systemImage: playback.paused ? "play.fill" : "pause.fill")
                    }.accessibilityIdentifier("playback.toggle")
                    #if os(tvOS)
                        .focused($focus, equals: .toggle)
                    #endif
                    Button { playback.seek(10); interact() } label: {
                        Label("Forward 10 seconds", systemImage: "goforward.10")
                    }
                    #if os(tvOS)
                        .focused($focus, equals: .forward)
                    #endif
                }.buttonStyle(.glass).labelStyle(.iconOnly).controlSize(.large)
            }
            #if os(macOS)
                .foregroundStyle(.white)
            #endif
            .padding(14)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 1000)
            #if os(tvOS)
                .focusSection()
            #endif
        }
    }
#endif

#endif
struct SavedSubtitleView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    #if KATER_IOS15
    @ObservedObject var session: SubtitleSession
    #else
    let session: SubtitleSession
    #endif
    @State private var confirmRemoval = false

    var body: some View {
        Form {
            if session.working {
                Section {
                    ProgressView("Checking subtitles…")
                    Button("Cancel") { session.cancel() }
                }
            }
            if let message = session.message { Text(LocalizedStringKey(message)).font(.footnote) }
            if let saved = session.saved {
                Section {
                    description(saved.option)
                    if session.active != nil {
                        Button("Return to Original Subtitles") { session.useBuiltIn() }
                        Text("Adjust the timing in Playback Info.").font(.footnote)
                    } else {
                        Button("Use Saved Subtitle") { session.enableSaved() }
                    }
                    Button("Remove Subtitle", role: .destructive) { confirmRemoval = true }
                }.disabled(session.working)
            }
        }
        #if !os(tvOS)
        #if !KATER_IOS15
        .formStyle(.grouped)
        #endif
        #endif
        .navigationTitle("Saved subtitle")
        .confirmationDialog("Remove this subtitle and its timing?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Remove Subtitle", role: .destructive) {
                session.remove()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func description(_ option: SubtitleOption) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: option.release).lineLimit(3)
            let match = session.message == nil ? locale.label(option.exact ? "File match" : "Title only") : nil
            let flags = [option.language.uppercased(), match,
                         option.hearingImpaired ? "SDH" : nil, option.foreignOnly ? locale.label("Foreign dialogue") : nil,
                         option.translated ? locale.label("Machine translation") : nil].compactMap { $0 }
            Text(verbatim: flags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
