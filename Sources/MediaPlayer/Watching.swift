import MediaCore
import SwiftUI

private struct SkipPicker: View {
    let title: LocalizedStringKey
    let field: ConfigurationSnapshot.Preference
    @AppStorage private var mode: SkipMode

    init(_ title: LocalizedStringKey, field: ConfigurationSnapshot.Preference, kind: String) {
        self.title = title
        self.field = field
        _mode = AppStorage(wrappedValue: SkipMode.mode(for: kind), field.rawValue)
    }

    var body: some View {
        Picker(title, selection: $mode) {
            Text("Off").tag(SkipMode.off)
            Text("Manual").tag(SkipMode.manual)
            Text("Automatic").tag(SkipMode.automatic)
        }.accessibilityIdentifier(field.rawValue)
    }
}

struct EpisodeOptions: View {
    @AppStorage("playback.lookup.introDB") private var introDB = false
    @AppStorage("playback.lookup.theIntroDB") private var theIntroDB = false
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = ViewingPreferences.autoplayByDefault

    var body: some View {
        Toggle("Autoplay Next Episode", isOn: $autoplay)
            .accessibilityIdentifier("settings.autoplay")
        SkipPicker("Skip Intro", field: .introMode, kind: "Intro")
        SkipPicker("Skip Recap", field: .recapMode, kind: "Recap")
        SkipPicker("Skip Credits", field: .creditsMode, kind: "Outro")
        #if os(tvOS)
            Text("Community Skip Buttons").font(.headline)
            communitySettings
        #else
            DisclosureGroup("Community Skip Buttons") { communitySettings }
        #endif
    }

    private var communitySettings: some View {
        Group {
            Text("For missing markers only. IntroDB.app receives the IMDb series ID and episode numbers. TheIntroDB.org receives the TVDB series ID, episode numbers and runtime. Community timings always require a tap.")
                .font(.subheadline)
            Toggle("TheIntroDB.org", isOn: $theIntroDB)
            Toggle("IntroDB.app", isOn: $introDB)
        }
    }
}

/// A menu picker can truncate its own selected value even when there is
/// vertical space. Build the visible value and the menu from the same choices.
private struct PlaybackPicker<Value: Hashable>: View {
    #if os(iOS)
        @Environment(\.colorSchemeContrast) private var contrast
        private var detailColor: Color {
            .primary.opacity(contrast == .increased ? 0.88 : 0.72)
        }
    #endif
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(Value, Text)]

    init(_ title: LocalizedStringKey, selection: Binding<Value>, choices: [(Value, Text)]) {
        self.title = title
        _selection = selection
        self.choices = choices
    }

    private var picker: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.0) { value, label in label.tag(value) }
        }
    }

    var body: some View {
        #if os(iOS)
            if let value = choices.first(where: { $0.0 == selection })?.1 {
                Menu {
                    picker.pickerStyle(.inline)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(title).foregroundStyle(Color.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote.weight(.semibold))
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .foregroundStyle(detailColor)
                                .accessibilityHidden(true)
                        }
                        value.foregroundStyle(detailColor)
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .accessibilityLabel(Text(title))
                .accessibilityValue(value)
            } else {
                picker
            }
        #else
            picker
        #endif
    }
}

private struct AutoplaySettings: View {
    @AppStorage("playback.countdown") private var seconds = 10
    @AppStorage("playback.limit") private var limit = 0
    @AppStorage("playback.checkIn") private var checkIn = 3

    var body: some View {
        Section {
            PlaybackPicker("Countdown", selection: $seconds,
                           choices: [5, 10, 15, 30].map { ($0, Text("\($0) seconds")) })
            PlaybackPicker("Stop After", selection: $limit,
                           choices: [(0, Text("No Limit")), (1, Text("Current Item"))]
                               + (2...10).map { ($0, Text("\($0) items")) })
            PlaybackPicker("Still Watching?", selection: $checkIn,
                           choices: [(0, Text("Off"))] + (2...5).map { ($0, Text("After \($0) items")) })
        } header: {
            #if !os(iOS)
                Text("Autoplay")
            #endif
        } footer: {
            Text("The limit includes the current movie or episode. After unattended playback, confirmation is required to continue.")
        }
    }
}

#if os(macOS)
enum MacAction: String, CaseIterable, Identifiable {
    case play = "Play or Pause"
    case back = "Back 10 Seconds"
    case forward = "Forward 10 Seconds"
    case previous = "Previous Channel"
    case next = "Next Channel"
    case full = "Full Screen"
    case last = "Last Channel"
    var id: String { rawValue }

    var defaultKey: KeyEquivalent {
        switch self {
        case .play: .space
        case .back: .leftArrow
        case .forward: .rightArrow
        case .previous: .upArrow
        case .next: .downArrow
        case .full: "f"
        case .last: "r"
        }
    }

    func key(_ mapping: String) -> KeyEquivalent {
        guard let index = Self.allCases.firstIndex(of: self), mapping.count == Self.allCases.count else { return defaultKey }
        let letter = Array(mapping)[index]
        return letter == "-" ? defaultKey : KeyEquivalent(letter)
    }

    func binding(_ mapping: Binding<String>) -> Binding<String> {
        Binding(get: {
            let code = key(mapping.wrappedValue)
            return code == defaultKey ? "-" : String(code.character)
        }, set: { newValue in
            var keys = Self.allCases.map { $0.key(mapping.wrappedValue).character }
            guard let index = Self.allCases.firstIndex(of: self), let code = newValue.first else { return }
            keys[index] = code == "-" ? defaultKey.character : code
            guard Set(keys).count == keys.count else { return }
            mapping.wrappedValue = String(zip(Self.allCases, keys).map { $0.defaultKey.character == $1 ? "-" : $1 })
        })
    }
}

private struct MacControls: View {
    @AppStorage("mac.shortcuts") private var mapping = ""
    @AppStorage("mac.scrollSeek") private var scroll = false
    @AppStorage("mac.sideButtons") private var mouse = true
    @AppStorage("mac.above") private var above = false
    var body: some View {
        Section("Mac Controls") {
            Toggle("Keep player on top", isOn: $above)
            Toggle("Seek with scroll wheel", isOn: $scroll)
            Toggle("Use mouse side buttons", isOn: $mouse)
        }
        Section("Keyboard Shortcuts") {
            ForEach(MacAction.allCases) { action in
                Picker(LocalizedStringKey(action.rawValue), selection: action.binding($mapping)) {
                    Text("Default").tag("-")
                    ForEach(Array("abcdefghijklmnopqrstuvwxyz"), id: \.self) { letter in
                        if !MacAction.allCases.contains(where: {
                            $0 != action && ($0.key(mapping).character == letter || $0.defaultKey.character == letter)
                        }), letter != action.defaultKey.character {
                            Text(String(letter).uppercased()).tag(String(letter))
                        }
                    }
                }
            }
            Button("Restore Default Shortcuts") { mapping = "" }
        }
    }
}
#endif

struct PlaybackSettings: View {
    @Environment(\.locale) private var locale
    @AppStorage(ViewingPreferences.smartResume) private var smartResume = false
    @AppStorage(ViewingPreferences.audio) private var audio = "original"
    @AppStorage(ViewingPreferences.subtitles) private var subtitles = "server"
    #if !KATER_AV_ONLY
        @AppStorage(ViewingPreferences.avPlayerOnly) private var avOnly = false
    #endif
    @AppStorage(ViewingPreferences.transcoding) private var transcoding = TranscodingPolicy.never
    @AppStorage(ViewingPreferences.bitrate) private var bitrate = 0

    @AppStorage(ViewingPreferences.replayCaptions) private var replayCaptions = false
    @AppStorage(ViewingPreferences.liveHistory) private var liveHistory = false

    private var languages: [(String, Text)] {
        ViewingPreferences.languages.map { code in
            (code, Text(verbatim: locale.localizedString(forLanguageCode: code) ?? code))
        }
    }

    var body: some View {
        Form {
            Section {
                EpisodeOptions()
            } header: {
                Text("Episodes")
            } footer: {
                Text(
                    "Manual credits count down near the end. Automatic starts at the final credits marker. Off waits until playback ends."
                )
                    #if os(tvOS)
                        .foregroundStyle(.white.opacity(0.90)).font(.callout)
                    #endif
            }
            Section {
                destination("Autoplay", symbol: "play.rectangle.on.rectangle") {
                    AutoplaySettings()
                }
                destination("Audio & Subtitles", symbol: "captions.bubble") {
                    trackPreferences
                    CaptionStyleSettings()
                }
                destination("Player & Streaming", symbol: "play.tv") {
                    streaming
                }
                #if os(macOS)
                    destination("Mac Controls", symbol: "keyboard") { MacControls() }
                #endif
            }
            Section {
                Toggle("Smart Resume", isOn: $smartResume)
                    .accessibilityIdentifier("settings.smartResume")
            } footer: {
                Text("Resume 10 seconds earlier after a break of at least 15 minutes.")
            }
        }
        #if !os(tvOS)
            #if !KATER_IOS15
            .formStyle(.grouped)
            #endif
        #endif
        .navigationTitle("Playback")
    }

    private func destination<Content: View>(_ title: LocalizedStringKey, symbol: String,
        @ViewBuilder content: @escaping () -> Content) -> some View {
        NavigationLink {
            Form(content: content)
                #if !os(tvOS)
                    #if !KATER_IOS15
                    .formStyle(.grouped)
                    #endif
                #endif
                .navigationTitle(title)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    @ViewBuilder private var trackPreferences: some View {
        Section {
            PlaybackPicker("Audio", selection: $audio, choices: [("original", Text("Original"))] + languages)
            PlaybackPicker("Subtitles", selection: $subtitles, choices: [
                ("server", Text("Jellyfin default")), ("forced", Text("Forced only")), ("off", Text("Off")),
            ] + languages)
        } header: {
            Text("New titles")
        } footer: {
            if subtitles == "forced" {
                Text("Only forced subtitles in the audio language are shown.")
            }
            Text(
                "Resuming keeps Jellyfin’s saved selection. Track choices made during playback take priority for that series."
            )
        }
        Section {
            Toggle("Show subtitles on skip back", isOn: $replayCaptions)
        } footer: {
            Text("Temporary subtitles use available text tracks.")
        }
    }

    @ViewBuilder private var streaming: some View {
        Section {
            #if !KATER_AV_ONLY
                PlaybackPicker("Player", selection: $avOnly, choices: [
                    (false, Text("Automatic")), (true, Text("AVPlayer only")),
                ])
            #endif
            PlaybackPicker("Server Transcoding", selection: $transcoding, choices: [
                (.directOnly, Text("Direct Play only")), (.never, Text("Off")),
                (.audioOnly, Text("Audio Only")), (.whenNeeded, Text("When Needed")),
            ])
            if transcoding == .whenNeeded {
                PlaybackPicker("Streaming Quality", selection: $bitrate, choices: [
                    (0, Text("Automatic")), (20_000_000, Text("20 Mbps")),
                    (8_000_000, Text("8 Mbps")), (3_000_000, Text("3 Mbps")),
                ])
            }
        } header: {
            Text("Jellyfin on this device")
        } footer: {
            #if !KATER_AV_ONLY
                if !avOnly {
                    Text("Automatic selects AVPlayer or MPV to suit the file.")
                }
            #endif
            switch transcoding {
            case .directOnly:
                Text("Open the original file only. No repackaging or conversion.")
            case .never:
                Text(
                    "Use the original video and audio. Jellyfin can repackage them without re-encoding. Incompatible tracks stay off."
                )
            case .audioOnly:
                Text("Allow Jellyfin to convert incompatible audio. Video stays unchanged at its original bitrate.")
            case .whenNeeded:
                Text("Allow audio and video conversion. A lower bitrate can increase server load.")
            }
        }
        Section {
            Toggle("Keep up to a minute of live TV", isOn: $liveHistory)
        } footer: {
            Text("The live buffer uses memory for MPEG-TS channels. HLS channels use the provider’s playback window.")
        }
    }
}

#if !KATER_IOS15
struct NextEpisodeView: View {
    let film: Film
    @Environment(Playback.self) private var playback
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = ViewingPreferences.autoplayByDefault

    var body: some View {
        ZStack {
            Artwork(film: film, still: true)
                .overlay(
                    LinearGradient(
                        colors: [.black.opacity(0.38), .black.opacity(0.95)],
                        startPoint: .top, endPoint: .bottom)
                )
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Up Next", systemImage: "play.rectangle.on.rectangle.fill")
                        .font(.headline)
                    Text(film.name).font(.largeTitle.bold())
                    Text(film.subtitle).font(.title3.weight(.medium))
                    if !film.overview.isEmpty { Text(film.overview).spoiler(for: film).lineLimit(3) }
                    if autoplay && playback.confirmNext {
                        Text("Still watching?").font(.title2.bold()).accessibilityIdentifier("next.confirm")
                    }
                    NextActions(film: film, credits: false)
                    Button("Close") { playback.stop() }
                        .playbackButtonStyle().controlSize(.large).accessibilityIdentifier("playback.close")
                }
                .padding(24).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment)
        }
        .environment(\.colorScheme, .dark)
        #if os(tvOS) || os(macOS)
            .onExitCommand { playback.stop() }
        #endif
    }
}

extension Playback {
    /// Keep the same clock when a short outro ends during a countdown.
    fileprivate func countDown(to id: String, credits: Bool) async {
        if run.remaining == 0 && !credits { tickAutoplay(for: id); return }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled else { return }
            tickAutoplay(for: id)
            if run.remaining == 0 { return }
        }
    }
}

#if os(tvOS)
    struct TVEpisodePrompt: View {
        let action: TVEpisodeAction
        let controls: Bool
        let cancel: () -> Void
        @Environment(Playback.self) private var playback
        @Environment(\.scenePhase) private var scenePhase
        @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
        @AppStorage(ViewingPreferences.autoplay) private var autoplay = ViewingPreferences.autoplayByDefault
        @FocusState private var focused: Bool

        var body: some View {
            HStack(spacing: 24) {
                switch action {
                case .skip(let marker):
                    Button {
                        playback.skip(marker)
                    } label: {
                        Label(marker.skipLabel, systemImage: "forward.end.fill")
                    }
                    .focused($focused)
                    .accessibilityIdentifier("playback.skip")
                case .next(let marker):
                    if let next = playback.nextDestination {
                        let timed = marker != nil && autoplay && !voiceOver && !playback.run.cancelled
                            && !playback.confirmNext && playback.creditsNext?.id == next.id
                        let running = timed && !playback.paused && scenePhase == .active
                        let remaining = playback.run.remaining ?? playback.countdownSeconds
                        Button {
                            guard playback.episodeAction(controls: controls) == action,
                                playback.nextDestination?.id == next.id else { return }
                            playback.advance()
                        } label: {
                            let title: LocalizedStringKey = next.isEpisode ? "Next Episode" : "Play Next"
                            let countdown: LocalizedStringKey = next.isEpisode ? "Play Next in \(remaining)" : "Next Item in \(remaining)"
                            Label(timed && remaining > 0 ? countdown : title, systemImage: "play.fill")
                                .monospacedDigit()
                        }
                        .focused($focused)
                        .accessibilityIdentifier("playback.next")
                        .task(id: running ? next.id : nil) {
                            if running { await playback.countDown(to: next.id, credits: true) }
                        }
                        if timed {
                            Button("Cancel", action: cancel)
                                .accessibilityLabel("Cancel Autoplay")
                                .accessibilityIdentifier("next.cancel")
                        }
                    }
                }
            }
            .playbackButtonStyle()
            .controlSize(.large)
            .task(id: controls || voiceOver ? nil : action) {
                // AVKit and the transport relinquish focus as the controls fade.
                guard !controls, !voiceOver else { return }
                await Task.yield()
                if !Task.isCancelled { focused = true }
            }
        }
    }
#endif

struct NextActions: View {
    let film: Film
    let credits: Bool
    @Environment(Playback.self) private var playback
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = ViewingPreferences.autoplayByDefault

    private var automatic: Bool {
        autoplay && !playback.run.cancelled && !playback.confirmNext && !voiceOver && !playback.stopAfterItem
    }

    var body: some View {
        let remaining = playback.run.remaining ?? playback.countdownSeconds
        let running = automatic && scenePhase == .active && (!credits || !playback.paused)
        if !credits || automatic || (voiceOver && autoplay && !playback.run.cancelled && !playback.confirmNext) {
            let layout = credits ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 12))
            layout {
                Button {
                    playback.advance()
                } label: {
                    let manual: LocalizedStringKey = film.isEpisode ? "Play Next Episode" : "Play Next"
                    let title: LocalizedStringKey = automatic && remaining > 0 ? "Play Next in \(remaining)" : manual
                    Label(title, systemImage: "play.fill")
                        .font(.headline.monospacedDigit()).frame(maxWidth: credits ? nil : .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large).tint(.white).foregroundStyle(.black)
                    .accessibilityIdentifier("next.play")
                if automatic {
                    Button { playback.cancelAutoplay() } label: {
                        if credits {
                            Image(systemName: "xmark").accessibilityLabel("Cancel Autoplay")
                        } else { Text("Cancel Autoplay") }
                    }.playbackButtonStyle().controlSize(.large).accessibilityIdentifier("next.cancel")
                }
            }
            .task(id: running) {
                if running { await playback.countDown(to: film.id, credits: credits) }
            }
        }
    }
}
#endif
