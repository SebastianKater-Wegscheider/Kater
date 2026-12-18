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
    let value: Int
    let step: Int
    let update: (Int) -> Void

    var body: some View {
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
    }

    private var offset: some View {
        Text(verbatim: "\(value) ms").monospacedDigit()
            .accessibilityLabel("\(value) milliseconds")
    }

    private var earlier: some View {
        Button("Earlier") { update(value - step) }.disabled(value <= -10_000)
    }

    private var later: some View {
        Button("Later") { update(value + step) }.disabled(value >= 10_000)
    }
}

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
                if let session = playback.subtitles {
                    Section("Subtitles") {
                        NavigationLink("OpenSubtitles") { OnlineSubtitleView(session: session) }
                            .accessibilityIdentifier("playback.opensubtitles")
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

/// The preview is the quota-consuming download. Applying a preview never
/// requests the same link a second time.
struct OnlineSubtitleView: View {
    @Environment(\.locale) private var locale
    let session: SubtitleSession
    @State private var language = ""
    @State private var automatic = false
    @State private var key = ""
    @State private var username = ""
    @State private var password = ""
    @State private var title = ""
    @State private var candidate: SubtitleOption?
    @State private var editing = false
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
                Section("Saved subtitle") {
                    description(saved.option)
                    if session.active != nil {
                        Button("Return to Original Subtitles") { session.useBuiltIn() }
                        Text("Adjust the timing in Playback Info.").font(.footnote)
                    } else {
                        Button("Use Saved Subtitle") { session.enableSaved() }
                    }
                    Button("Remove Subtitle", role: .destructive) { confirmRemoval = true }
                }.disabled(session.working)
            } else if session.removed && session.automatic {
                Button("Allow Automatic Downloads Again for This File") { session.permitAgain() }
            }
            if let file = session.preview {
                Section("Subtitle preview") {
                    description(file.option)
                    ForEach(Array(file.preview.enumerated()), id: \.offset) { _, cue in
                        VStack(alignment: .leading) {
                            Text(verbatim: cue.start.timestamp).font(.caption.monospacedDigit())
                            Text(verbatim: String(cue.text.prefix(300))).lineLimit(4)
                        }
                    }
                    Button(session.saved == nil ? "Use Subtitle" : "Replace Saved Subtitle") { session.applyPreview() }
                    Button("Discard Preview") { session.dismissPreview() }
                }.disabled(session.working)
            }
            if session.configured && !editing {
                Section {
                    LabeledContent("Language", value: session.language.uppercased())
                    LabeledContent("Automatic for this source", value: session.automatic ? "On" : "Off")
                    TextField("Optional movie or episode title", text: $title).autocorrectionDisabled()
                    Button(title.isEmpty ? "Search by File" : "Search by File and Title") {
                        session.search(title: title)
                    }.disabled(title.isEmpty && !session.direct)
                    Button("Language & Account") { resetForm(); editing = true }
                } footer: {
                    Text("Search sends a file fingerprint and language to OpenSubtitles. Only a title entered here is shared. Converted streams need a title. Previewing a result uses one download.")
                }.disabled(session.working)
                if let remaining = session.remaining {
                    LabeledContent("Reported downloads remaining", value: String(remaining))
                }
                if !session.results.isEmpty {
                    Section("Available releases") {
                        ForEach(session.results) { option in
                            Button {
                                if session.saved?.option == option { session.enableSaved() }
                                else if session.preview?.option != option { candidate = option }
                            } label: { description(option) }
                        }
                    }.disabled(session.working)
                }
            } else {
                configuration
            }
        }
        #if !os(tvOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("OpenSubtitles")
        .onAppear { resetForm() }
        .onDisappear { key = ""; password = ""; username = "" }
        .onChange(of: session.configured) { resetForm() }
        .onChange(of: session.settingsRevision) { resetForm(); editing = false }
        .confirmationDialog("Preview using one download?", isPresented: Binding(
            get: { candidate != nil }, set: { if !$0 { candidate = nil } }), presenting: candidate) { item in
            Button("Download Preview") { session.preview(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(verbatim: item.release)
        }
        .confirmationDialog("Remove this subtitle and its timing?", isPresented: $confirmRemoval) {
            Button("Remove Subtitle", role: .destructive) { session.remove() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private let languages = ["en","es","fr","it","de","pt","pt-br","nl","sv","pl","ja","ko","zh-cn","ar"]

    private var configuration: some View {
        Group {
            Section("OpenSubtitles access") {
                SecureField(session.configured ? "New API key (optional)" : "OpenSubtitles API key", text: $key)
                    .autocorrectionDisabled()
                TextField("Username (optional)", text: $username).autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    #endif
                SecureField("Account password", text: $password)
                Text("Use an authorised application key. Sign in to use an account allowance. Keychain stores the key and session for this profile. The password is used only for sign-in.").font(.footnote)
            }
            Section("Subtitle preferences") {
                Picker("Language", selection: $language) {
                    ForEach(languages, id: \.self) { code in
                        Text(verbatim: locale.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                    if !languages.contains(language) {
                        Text(verbatim: language.uppercased()).tag(language)
                    }
                }
                ConnectionField("Language code", text: $language).autocorrectionDisabled()
                    #if !os(macOS)
                        .textInputAutocapitalization(.never)
                    #endif
                if session.persistent && session.direct {
                    Toggle("Automatically Download for This Source", isOn: $automatic)
                    Text("When no subtitle is selected, send a file fingerprint and language at playback start. A single matching release may use one download. No title or path is included.").font(.footnote)
                } else {
                    Text("Automatic downloads require a remembered source and a direct file.").font(.footnote)
                }
                Button("Save Settings") {
                    session.configure(key: key, username: username, password: password, language: language, automatic: automatic)
                    key = ""
                    username = ""
                    password = ""
                }.disabled((!session.configured && key.isEmpty) || language.isEmpty || username.isEmpty != password.isEmpty)
                if session.configured {
                    Button("Cancel Changes") { editing = false; resetForm() }
                    ForgetSubtitleAccessButton { session.unlink() }
                }
            }
        }.disabled(session.working)
    }

    private func resetForm() {
        language = session.language
        automatic = session.automatic
        key = ""
        username = ""
        password = ""
    }

    private func description(_ option: SubtitleOption) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: option.release).lineLimit(3)
            let flags = [option.language.uppercased(), locale.label(option.exact ? "File match" : "Title only"),
                         option.hearingImpaired ? "SDH" : nil, option.foreignOnly ? locale.label("Foreign dialogue") : nil,
                         option.translated ? locale.label("Machine translation") : nil].compactMap { $0 }
            Text(verbatim: flags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
