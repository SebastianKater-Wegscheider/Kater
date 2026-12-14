import MediaCore
import SwiftUI

struct PlaybackSettings: View {
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = false
    @AppStorage(ViewingPreferences.audio) private var audio = "original"
    @AppStorage(ViewingPreferences.subtitles) private var subtitles = "server"
    #if !KATER_AV_ONLY
        @AppStorage(ViewingPreferences.avPlayerOnly) private var avOnly = false
    #endif
    @AppStorage(ViewingPreferences.transcoding) private var transcoding = TranscodingPolicy.never
    @AppStorage(ViewingPreferences.bitrate) private var bitrate = 0

    @AppStorage(ViewingPreferences.replayCaptions) private var replayCaptions = false
    @AppStorage(ViewingPreferences.liveHistory) private var liveHistory = false

    private var languages: some View {
        ForEach(ViewingPreferences.languages, id: \.self) { code in
            Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Autoplay Next Episode", isOn: $autoplay)
                    .accessibilityIdentifier("settings.autoplay")
            } footer: {
                Text(
                    "After an episode ends, you have 10 seconds to cancel. Playback waits while the app is in the background."
                )
            }
            Section {
                Picker("Audio", selection: $audio) {
                    Text("Original when available").tag("original")
                    languages
                }
                Picker("Subtitles", selection: $subtitles) {
                    Text("Jellyfin default").tag("server")
                    Text("Off").tag("off")
                    languages
                }
            } header: {
                Text("New titles")
            } footer: {
                Text(
                    "Resuming keeps Jellyfin’s saved selection. Track choices made during playback take priority for that series."
                )
            }
            Section {
                Toggle("Show subtitles on skip back", isOn: $replayCaptions)
                Toggle("Keep up to a minute of live TV", isOn: $liveHistory)
            } footer: {
                Text("Temporary subtitles use available text tracks. The live buffer uses memory for MPEG-TS channels. HLS channels use the provider’s playback window.")
            }
            Section {
                #if !KATER_AV_ONLY
                    Picker("Player", selection: $avOnly) {
                        Text("Automatic (AVPlayer + MPV)").tag(false)
                        Text("AVPlayer only").tag(true)
                    }
                #endif
                Picker("Server Transcoding", selection: $transcoding) {
                    Text("Direct Play only").tag(TranscodingPolicy.directOnly)
                    Text("Off").tag(TranscodingPolicy.never)
                    Text("Audio Only").tag(TranscodingPolicy.audioOnly)
                    Text("When Needed").tag(TranscodingPolicy.whenNeeded)
                }
                if transcoding == .whenNeeded {
                    Picker("Streaming Quality", selection: $bitrate) {
                        Text("Automatic").tag(0)
                        Text("20 Mbps").tag(20_000_000)
                        Text("8 Mbps").tag(8_000_000)
                        Text("3 Mbps").tag(3_000_000)
                    }
                }
            } header: {
                Text("Jellyfin on this device")
            } footer: {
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
        }
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .navigationTitle("Playback")
    }
}

struct NextEpisodeView: View {
    let film: Film
    @Environment(Playback.self) private var playback
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = false
    @State private var cancelled = false
    @State private var remaining = 10

    private var running: Bool { autoplay && !cancelled && !voiceOver && scenePhase == .active }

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
                    if !film.overview.isEmpty { Text(film.overview).lineLimit(3) }
                    Button {
                        playback.advance()
                    } label: {
                        Label(running ? "Play Next in \(remaining)" : "Play Next Episode", systemImage: "play.fill")
                            .font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).tint(.white).foregroundStyle(.black)
                        .accessibilityIdentifier("next.play")
                    if running {
                        Button("Cancel Autoplay") { cancelled = true }
                            .buttonStyle(.glass).controlSize(.large).accessibilityIdentifier("next.cancel")
                    }
                    Button("Close") { playback.stop() }
                        .buttonStyle(.glass).controlSize(.large).accessibilityIdentifier("playback.close")
                }
                .padding(24).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment)
        }
        .environment(\.colorScheme, .dark)
        .task(id: running) {
            guard running else { return }
            while remaining > 0 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !Task.isCancelled, running, playback.nextEpisode?.id == film.id else { return }
                remaining -= 1
            }
            if running && !Task.isCancelled { playback.advance() }
        }
        #if os(tvOS) || os(macOS)
            .onExitCommand { playback.stop() }
        #endif
    }
}
