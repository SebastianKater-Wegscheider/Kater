import AVKit
import MediaCore
import SwiftUI

struct NowPlaying: View {
    var opening = false
    let recover: (UUID?) -> Void
    @Environment(Playback.self) private var playback
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    // Revocation hides the film from normal library lookup. Only the exact
    // connection that started this playback can be offered for renewal.
    private var rejectedAccount: UUID? {
        guard case .film(let film, let account) = playback.choice, account.source.isMediaServer,
              account.owns(film.id), library.connections[account.id] == account else { return nil }
        return account.id
    }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    @State private var panel: ViewingPanel?
    @AppStorage("caption.position") private var captionPosition = "bottom"
    @State private var visible = true
    @State private var languages = false
    @State private var info = false
    @State private var timing = false
    @State private var browsing = false
    #if os(tvOS)
        @FocusState private var browserFocused: Bool
        @FocusState private var liveFocus: TVTransportFocus?
        @FocusState private var videoFocus: TVVideoFocus?
        @State private var more = false
        @State private var returnFocus: TVVideoFocus = .toggle
        @State private var trackReturnItem: Film.ID?

        private var initialVideoFocus: TVVideoFocus {
            if let item = trackReturnItem, playback.ticket?.item.id == item, playback.paused { return .tracks }
            return .toggle
        }
        @State private var lastTrack: Int?
        @State private var scrubbing = false

        private var videoPanelOpen: Bool {
            more || browsing || languages || info || scrubbing || panel != nil
        }
        @FocusState private var pictureFocused: Bool
        @State private var quickChange = false
        @State private var dismissedAction: TVEpisodeAction?

        private var episodeAction: TVEpisodeAction? {
            guard !opening, !timing, !videoPanelOpen,
                let action = playback.episodeAction(controls: showingControls || playback.showsTimeline)
            else { return nil }
            return dismissedAction == action ? nil : action
        }

        private func dismissEpisodeAction(_ action: TVEpisodeAction) {
            if case .next(let marker) = action, marker != nil { playback.cancelAutoplay() }
            dismissedAction = action
        }

        private var remoteCanStep: Bool {
            playback.canStep && !showingControls && (quickChange || !playback.showsTimeline) && !opening
                && playback.issue == nil && !timing && !browsing && !info && !languages && panel == nil
                && !voiceOver && playback.secondChannel == nil && playback.multiviewIssue == nil
        }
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
        @State private var wheel = 0.0
        @AppStorage("mac.above") private var above = false
    #endif

    private var tuning: Bool {
        !opening && playback.choice?.isLive == true && !playback.ready && playback.issue == nil
    }

    private var showingControls: Bool {
        #if os(tvOS)
            if quickChange && !voiceOver { return false }
        #endif
        return tuning || playback.pendingChannel != nil || (playback.ready && (visible || playback.paused || voiceOver))
    }

    private var controlShade: some View {
        #if os(tvOS)
            let shade = LinearGradient(stops: [
                .init(color: .black.opacity(0.88), location: 0),
                .init(color: .black.opacity(0.70), location: 0.56),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .frame(height: 265)
        #else
            let shade = LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 168)
        #endif
        return shade.frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea().allowsHitTesting(false)
    }

    private var topCaptionInset: CGFloat {
        #if os(tvOS)
            if quickChange || showingControls { return 214 }
        #endif
        return showingControls ? 148 : 34
    }

    #if os(iOS)
        @Environment(\.verticalSizeClass) private var height
        @State private var stationFilter = PortraitChannelFilter()
        private var portraitControls: Bool { MobilePlayer.usesPortraitControls(height) }
    #else
        private var portraitControls: Bool { false }
    #endif

    private var countdownInset: CGFloat {
        #if os(iOS)
            104
        #else
            captionInset + 52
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

    private var usesEpisodeControls: Bool {
        #if os(tvOS)
            playback.usesEpisodeControls
        #else
            false
        #endif
    }

    private var player: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            #if os(iOS)
                if playback.issue == nil {
                    MobilePlayer(presented: !opening, browsing: $browsing, panel: $panel, stationFilter: $stationFilter)
                        .sheet(isPresented: $browsing) {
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
                        #if os(macOS)
                            .onContinuousHover { event in if case .active = event { showControls() } }
                            .onTapGesture { playback.toggle(); showControls() }
                        #else
                            .focusable(playback.ticket == nil && !showingControls && !timing && !remoteCanStep)
                            .onTapGesture { showControls() }
                        #endif
                } else if playback.retainsVideoSurface || (playback.issue == nil && attachSurface) {
                    NativePlayer(player: playback.player)
                        #if os(tvOS) && !KATER_AV_ONLY
                        .id(playback.nativeSurfaceID)
                        #else
                        .id(playback.startedAt)
                        #endif
                        .ignoresSafeArea()
                        .allowsHitTesting(playback.ready)
                        .accessibilityHidden(!playback.ready)
                        #if os(macOS)
                            .onContinuousHover { event in if case .active = event { showControls() } }
                        #elseif os(tvOS)
                            .disabled(playback.ticket != nil || remoteCanStep || playback.retainsVideoSurface)
                        #endif
                }
                #if os(tvOS)
                    if playback.ticket != nil, playback.ready, !showingControls, !videoPanelOpen,
                        episodeAction == nil, !opening {
                        // Select reveals controls without also pausing the AVKit surface.
                        Color.clear.contentShape(Rectangle()).focusable()
                            .focusEffectDisabled()
                            .focused($pictureFocused)
                            .onAppear { pictureFocused = true }
                            .transition(.identity)
                            .onTapGesture { showControls() }
                            .accessibilityLabel("Show Controls")
                            .accessibilityIdentifier("playback.picture")
                    } else if remoteCanStep {
                        // Keep directional input on the picture across AVKit and mpv
                        // surface changes. Select hands focus back to the controls.
                        Color.clear.contentShape(Rectangle()).focusable()
                            .focusEffectDisabled()
                            .focused($pictureFocused)
                            .onAppear { pictureFocused = true }
                            .onTapGesture { showControls() }
                            .accessibilityIdentifier("live.picture")
                    }
                    if quickChange, playback.issue == nil, !voiceOver, let channel = playback.displayedChannel {
                        if !solid { controlShade }
                        LiveTitle(channel: channel)
                            .frame(maxWidth: 950, alignment: .leading)
                            .padding(22)
                            .background {
                                if solid { RoundedRectangle(cornerRadius: 24).fill(.black) }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .allowsHitTesting(false)
                    }
                #endif
            #endif
            if !portraitControls, playback.secondChannel != nil || playback.multiviewIssue != nil {
                MultiviewTile()
            }
            if let error = playback.issue {
                status {
                    VStack(spacing: 20) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).accessibilityHidden(true)
                        Text(playback.choice?.title ?? locale.label("Playback")).font(.title2.bold())
                        Group {
                            if playback.audioChoice != nil {
                                Text("The selected audio needs conversion. Choose another track to keep server transcoding off.")
                            } else if error == .rejected, case .file = playback.choice {
                                Text("Access denied. Check the account and read permissions.")
                            } else if error == .rejected, case .film = playback.choice, rejectedAccount == nil {
                                Text("This connection is no longer available.")
                            } else if playback.choice?.isLive == true, error == .missing || error == .unsupported {
                                // AVKit can report an unavailable playlist as an unsupported format.
                                Text("This channel is unavailable.")
                            } else {
                                Text(locale.label(error.localizedDescription))
                            }
                        }
                        .multilineTextAlignment(.center)
                        let layout = largeText || playback.canStep ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout())
                        layout {
                            Button("Back") { playback.leavePlayer() }
                            if let versions = playback.versionChoice?.versions {
                                Menu("Versions") { VersionButtons(versions: versions) {} }
                                    .playbackButtonStyle(prominent: true)
                            } else if let choice = playback.audioChoice {
                                Menu("Choose Audio") {
                                    ForEach(choice.tracks) { track in
                                        Button(track.label) { playback.chooseAudio(track) }
                                    }
                                }.playbackButtonStyle(prominent: true)
                            } else if error == .progressConflict {
                                Button("Choose Position") { recover(nil) }.playbackButtonStyle(prominent: true)
                            } else if error == .rejected, case .film = playback.choice {
                                if let connection = rejectedAccount {
                                    Button("Sign In Again") {
                                        guard rejectedAccount == connection else { return }
                                        recover(connection)
                                    }.playbackButtonStyle(prominent: true)
                                        .accessibilityIdentifier("playback.signIn")
                                }
                            } else {
                                Button("Try Again") { playback.retry() }.playbackButtonStyle(prominent: true)
                                if playback.canStep {
                                    Button("Next channel") { playback.step(forward: true, in: library) }
                                }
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
            } else if !playback.ready && !tuning {
                VStack(spacing: 12) {
                    ProgressView()
                    if playback.reconnecting { Text("Reconnecting…") }
                    #if os(tvOS)
                        if !opening { Button("Cancel") { playback.leavePlayer() } }
                    #elseif !os(iOS)
                        Button("Cancel") { playback.leavePlayer() }
                    #endif
                }
            }
            // On iPhone and iPad the timeline already shows the destination.
            // A second time badge would sit directly on top of Play/Pause.
            #if !os(iOS)
                if let time = playback.seekPreview, playback.ready {
                    ScrubPreview(seconds: time).id(playback.startedAt)
                        .accessibilityLabel("Playback position \(time.timestamp)")
                }
                if let text = playback.displayedCaption, playback.ready {
                    VStack {
                        if captionPosition != "top" { Spacer() }
                        StyledCaption(text: text)
                            .padding(.horizontal, 16)
                            .padding(.top, captionPosition == "top" ? topCaptionInset : 0)
                            .padding(.bottom, captionPosition == "raised" ? captionInset + 70 : captionInset)
                        if captionPosition == "top" { Spacer() }
                    }.allowsHitTesting(false)
                }
                if !usesEpisodeControls, !showingControls, let marker = playback.skipMarker {
                    skip(marker)
                        .playbackButtonStyle().controlSize(.large)
                        .padding(.trailing, 24).padding(.bottom, captionInset + 54)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                if timing && playback.canAdjustLiveAudio {
                    LiveTimingPanel(presented: $timing)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                } else if showingControls {
                    if !solid { controlShade.transition(.opacity) }
                    #if os(tvOS)
                        if playback.ticket != nil, !more, !browsing {
                            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                                .frame(height: 290)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                                .ignoresSafeArea().allowsHitTesting(false)
                        }
                    #endif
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
                                if !largeText, let channel = playback.displayedChannel {
                                    LiveTitle(channel: channel).allowsHitTesting(false)
                                }
                                Spacer(minLength: 0)
                                if !usesEpisodeControls {
                                    if let marker = playback.skipMarker { skip(marker) }
                                    if playback.canPlayNext { playNextButton }
                                }
                                if playback.choice?.isLive == true, let previous = playback.previousChannelID,
                                    library.stations[previous] != nil {
                                    Button { playback.returnToPrevious(in: library) } label: {
                                        Label("Last Channel", systemImage: "arrow.uturn.backward.circle")
                                    }.labelStyle(.iconOnly).accessibilityIdentifier("live.previous")
                                        .disabled(tuning)
                                }
                                #if os(tvOS)
                                    if playback.ticket == nil {
                                        browserButton("Channels").labelStyle(.iconOnly)
                                        optionsMenu
                                    }
                                #else
                                if playback.choice?.isLive == true {
                                    browserButton("Channels").labelStyle(.iconOnly)
                                } else if case .film(let film, _) = playback.choice, film.isEpisode,
                                    library.catalogue.title(for: film) != nil
                                {
                                    browserButton("Episodes").labelStyle(.iconOnly)
                                }
                                optionsMenu
                                #endif
                                if playback.ticket != nil {
                                    Button {
                                        #if os(tvOS)
                                            trackReturnItem = playback.paused && !voiceOver ? playback.ticket?.item.id : nil
                                            returnFocus = .tracks
                                        #endif
                                        languages = true
                                    } label: {
                                        if largeText {
                                            Label("Audio & Subtitles", systemImage: "captions.bubble").labelStyle(
                                                .iconOnly)
                                        } else {
                                            Label("Audio & Subtitles", systemImage: "captions.bubble")
                                        }
                                    }.accessibilityIdentifier("playback.tracks")
                                    #if os(tvOS)
                                            .focused($videoFocus, equals: .tracks)
                                    #endif
                                    #if os(tvOS)
                                        Button { returnFocus = .more; more = true } label: {
                                            Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
                                        }
                                        .focused($videoFocus, equals: .more)
                                        .accessibilityIdentifier("playback.options")
                                        .accessibilityLabel("More")
                                    #endif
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
                        }.playbackButtonStyle().controlSize(.large)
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
                        if largeText || miniature, let channel = playback.displayedChannel {
                            LiveTitle(channel: channel)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(.black.opacity(solid ? 1 : 0.88), in: RoundedRectangle(cornerRadius: 12))
                                .allowsHitTesting(false)
                        }
                        if let fallback = playback.fallback { Text(locale.label(fallback)).padding().background(.black.opacity(0.8)) }
                        if !miniature { FinishTime() }
                        if playback.reportFailed {
                            Text("Progress hasn’t synced.").padding().background(.black.opacity(0.8))
                        }
                        Spacer()
                        #if os(tvOS)
                            if let ticket = playback.ticket, playback.ready {
                                TVVideoTimeline(duration: ticket.item.duration)
                            } else if playback.ticket == nil, playback.mpv != nil, playback.ready {
                                FileTransport(focus: $liveFocus) { showControls() }
                            }
                        #else
                            if playback.mpv != nil && playback.ready {
                                FileTransport { showControls() }
                            }
                        #endif
                    }
                    .padding(18)
                    .transition(.opacity)
                    #if os(tvOS)
                        .disabled(videoPanelOpen)
                        .accessibilityHidden(videoPanelOpen)
                        .opacity(more || browsing ? 0 : 1)
                    #endif
                    #if os(tvOS)
                        if let ticket = playback.ticket, playback.ready {
                            TVVideoTransport(focus: $videoFocus, initialFocus: initialVideoFocus, interact: showControls)
                                .disabled(videoPanelOpen)
                                .accessibilityHidden(videoPanelOpen)
                                .opacity(more || browsing ? 0 : 1)
                            if more {
                                TVPlaybackOptions(ticket: ticket, lastTrack: $lastTrack, browsing: $browsing, info: $info,
                                    scrubbing: $scrubbing, panel: $panel)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    #endif
                }
            #endif
        }
        .overlay(alignment: .bottomTrailing) {
            #if os(tvOS)
                if let action = episodeAction {
                    TVEpisodePrompt(action: action, controls: showingControls || playback.showsTimeline) {
                        dismissEpisodeAction(action)
                    }
                    .padding(.trailing, 32)
                    .padding(.bottom, episodeInset)
                }
            #endif
            if !usesEpisodeControls, !portraitControls, let next = playback.creditsNext, !opening, panel == nil, !browsing, !languages, !info {
                NextActions(film: next, credits: true)
                    .id(next.id)
                    .padding(.horizontal, 16)
                    .padding(.bottom, countdownInset)
            }
        }
    }

    private var presentedPlayer: some View {
        player
        .sheet(item: $panel) { ViewingSheet(panel: $0) }
        .environment(\.colorScheme, .dark)
        .onChange(of: playback.issue) { _, issue in
            if issue == .rejected, case .film(_, let account) = playback.choice {
                library.requestLogin(for: account)
            }
        }
        #if !os(iOS)
            .onChange(of: timing) { _, open in
                if open { timer?.cancel() } else { showControls() }
            }
            .onChange(of: playback.startedAt) { _, _ in timing = false }
            .onChange(of: playback.ready, initial: true) { _, ready in
                if ready {
                    restartTimer()
                } else {
                    timer?.cancel()
                    timing = false
                }
            }
            .onChange(of: playback.displayedChannel?.id) { _, _ in restartTimer() }
            #if os(tvOS)
                .modifier(TVBrowserPresentation(presented: $browsing))
            #else
                .sheet(isPresented: $browsing) {
                    PlayerBrowser().frame(minWidth: 470, minHeight: 440)
                }
            #endif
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
    }

    var body: some View {
        presentedPlayer
        #if os(tvOS)
            .sheet(isPresented: $scrubbing) {
                if let ticket = playback.ticket {
                    RemoteScrubber(duration: ticket.item.duration, time: playback.position, paused: playback.paused)
                }
            }
            .onChange(of: playback.choice?.filmID) { _, _ in lastTrack = nil }
            .onChange(of: videoPanelOpen) { _, open in
                if open { timer?.cancel() }
                else { showControls() }
            }
            .onChange(of: browsing) { _, open in
                if open { more = false }
            }
            .defaultFocus($videoFocus, returnFocus)
            .onChange(of: showingControls) { _, shown in
                if !shown { returnFocus = .toggle }
                else if playback.ticket != nil, !voiceOver, !videoPanelOpen { videoFocus = initialVideoFocus }
            }
            .onChange(of: playback.startedAt) { _, _ in
                returnFocus = .toggle
                more = false
                scrubbing = false
            }
            .onChange(of: playback.episodeAction(controls: true)) { _, action in
                if action != dismissedAction { dismissedAction = nil }
            }
            .onChange(of: showingControls || playback.showsTimeline) { _, shown in
                if shown { dismissedAction = nil }
            }
            .onChange(of: playback.issue) { _, issue in
                if issue != nil {
                    quickChange = false
                    trackReturnItem = nil
                }
            }
            .onChange(of: playback.ready && !languages) { _, available in
                // Switching audio may replace the entire AVPlayer transport.
                // Wait for the new controls and dismissal of the track sheet.
                guard available, trackReturnItem != nil else { return }
                if !voiceOver, initialVideoFocus == .tracks {
                    returnFocus = .tracks
                    videoFocus = .tracks
                }
                trackReturnItem = nil
            }
            .onExitCommand {
                if more { more = false }
                else if timing { timing = false }
                else if let action = episodeAction { dismissEpisodeAction(action) }
                else { playback.leavePlayer() }
            }
            .onPlayPauseCommand {
                playback.toggle()
                showControls()
            }
            .onChange(of: videoFocus) { from, to in
                // A spatial move can reach the nearest skip button without
                // delivering a directional command to the player.
                if from == .tracks || from == .more, to == .forward || to == .backward, playback.paused, !voiceOver {
                    videoFocus = .toggle
                }
            }
            .onMoveCommand(perform: moveVideo)
        #endif
        #if !os(iOS)
            .onChange(of: playback.paused) { _, _ in showControls() }
            .onChange(of: languages) { _, open in
                if open { timer?.cancel() } else { showControls() }
            }
        #endif
        #if os(macOS)
            .background(PlayerWindowLevel(floating: above || mac.mini))
            .onAppear {
                shortcuts = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .otherMouseDown, .scrollWheel]) { event in
                    guard event.window === NSApp.keyWindow, event.window?.sheetParent == nil,
                        !mac.detached || event.window === mac.videoWindow,
                        !(event.window?.firstResponder is NSTextView),
                        event.window?.attachedSheet == nil,
                        event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
                    else { return event }
                    if timing {
                        if event.type == .keyDown, event.keyCode == 53 { timing = false; return nil }
                        return event
                    }
                    if event.type == .scrollWheel {
                        guard playback.ticket != nil, playback.ready, UserDefaults.standard.bool(forKey: "mac.scrollSeek"),
                            !browsing, !info, !languages, panel == nil else { return event }
                        guard event.momentumPhase.isEmpty else { return nil }
                        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                            ? event.scrollingDeltaX : event.scrollingDeltaY
                        wheel += Double(delta)
                        let threshold = event.hasPreciseScrollingDeltas ? 48.0 : 1.0
                        if abs(wheel) >= threshold {
                            playback.seek(wheel > 0 ? 5 : -5)
                            wheel = 0
                        }
                        return nil
                    }
                    if event.type == .otherMouseDown {
                        guard UserDefaults.standard.object(forKey: "mac.sideButtons") as? Bool ?? true,
                            event.buttonNumber == 3 || event.buttonNumber == 4 else { return event }
                        let forward = event.buttonNumber == 4
                        if playback.canStep { playback.step(forward: forward, in: library) }
                        else if playback.ticket != nil { playback.seek(forward ? 10 : -10) }
                        else { return event }
                        return nil
                    }
                    if event.keyCode == 53 { playback.stop(); return nil }
                    let mapping = UserDefaults.standard.string(forKey: "mac.shortcuts") ?? ""
                    guard let key = event.charactersIgnoringModifiers?.first,
                        let action = MacAction.allCases.first(where: { $0.key(mapping).character == key })
                    else { return event }
                    switch action {
                    case .play: playback.toggle()
                    case .back: playback.seek(-10)
                    case .forward: playback.seek(10)
                    case .previous, .next:
                        guard playback.canStep else { return event }
                        playback.step(forward: action == .next, in: library)
                    case .last:
                        if !event.isARepeat { playback.returnToPrevious(in: library) }
                    case .full: event.window?.toggleFullScreen(nil)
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

    #if os(tvOS)
        private func moveVideo(_ direction: MoveCommandDirection) {
            guard !timing, !videoPanelOpen else { return }
            // Neither upper button sits directly above the centred transport.
            if direction == .down, videoFocus == .tracks || videoFocus == .more,
                playback.paused, playback.ready, !voiceOver
            {
                videoFocus = .toggle
                return
            }
            if remoteCanStep, direction == .up || direction == .down {
                quickChange = true
                playback.step(forward: direction == .down, in: library)
                restartTimer()
                return
            }
            if playback.mpv != nil, !showingControls {
                if direction == .left { playback.seek(-10) }
                if direction == .right { playback.seek(10) }
            }
            showControls()
            if direction == .up {
                if playback.canStep {
                    browserFocused = true
                } else if playback.ticket != nil, playback.paused, playback.ready, !voiceOver,
                    videoFocus != .tracks, videoFocus != .more {
                    videoFocus = .tracks
                }
            }
        }
    #endif

    private var optionsMenu: some View {
        Menu {
            LiveTimingAction(presented: $timing)
            Button { info = true } label: { Label("Playback Info", systemImage: "info.circle") }
            LiveSeekButtons()
            ViewingMenu(panel: $panel)
            if playback.ticket?.item.isEpisode == true { EpisodeOptions() }
        } label: {
            Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
        }.accessibilityIdentifier("playback.options").disabled(tuning)
        #if os(tvOS)
            .accessibilityLabel("More")
        #endif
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

    #if os(tvOS)
        private var episodeInset: CGFloat {
            let captions = playback.captions != nil || playback.usingDownloadedSubtitles || (playback.ticket?.captionIndex ?? -1) >= 0
            let lift: CGFloat = captions && captionPosition != "top" ? (captionPosition == "raised" ? 178 : 108) : 0
            return captionInset + 40 + lift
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
        Button(marker.skipLabel) {
            playback.skip(marker)
        }.accessibilityIdentifier("playback.skip")
    }

    @ViewBuilder private func status<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(iOS)
            VStack(spacing: 0) {
                ScrollView {
                    content().frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.center, for: .alignment)
                if portraitControls && playback.canBrowsePortraitChannels {
                    PortraitChannelList(filter: $stationFilter).frame(maxHeight: 260)
                }
            }
        #else
            content()
        #endif
    }

    private func showControls() {
        #if os(tvOS)
            quickChange = false
        #endif
        restartTimer()
    }

    private func restartTimer() {
        timer?.cancel()
        visible = true
        guard playback.ready else { return }
        #if os(tvOS)
            guard !videoPanelOpen else { return }
        #endif
        timer = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                #if os(tvOS)
                    guard !videoPanelOpen else { return }
                #endif
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    visible = false
                    #if os(tvOS)
                        quickChange = false
                    #endif
                }
            }
        }
    }

}

/// One title follows the viewer's selection from the first press through playback.
/// Keep the programme clock separate from the state of the video connection.
struct LiveTitle: View {
    @Environment(\.locale) private var locale
    @Environment(Playback.self) private var playback
    let channel: Channel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
            HStack(spacing: 12) {
                StationMark(channel: channel).id(channel.id)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(channel.name).font(.headline)
                        if playback.reconnecting && playback.pendingChannel == nil {
                            Text("Reconnecting…").font(.caption).layoutPriority(1)
                        } else if !playback.ready || playback.pendingChannel != nil {
                            Text("Tuning…").font(.caption).layoutPriority(1)
                        }
                    }
                    if let replay = channel.replayTitle {
                        Text(replay).font(.subheadline)
                    } else {
                        schedule(at: tick.date)
                    }
                }
            }
            .foregroundStyle(.white).lineLimit(1).truncationMode(.tail)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("live.title")
        }
    }

    @ViewBuilder private func schedule(at date: Date) -> some View {
        let show = channel.current(at: date)
        let next = channel.next(at: date)
        if let show {
            ViewThatFits(in: .horizontal) {
                Text("\(show.title) · until \(show.end.formatted(.dateTime.hour().minute().locale(locale)))")
                Text(show.title)
            }.font(.subheadline)
        }
        if show != nil || next != nil {
            HStack(spacing: 10) {
                if let show {
                    ProgressView(value: show.fraction(at: date))
                        .progressViewStyle(.linear).tint(.white)
                        .accessibilityLabel("Programme progress")
                        #if os(tvOS)
                            .frame(width: 128)
                        #else
                            .frame(width: 62)
                        #endif
                }
                if let next { Text("Next · \(next.title)").font(.caption) }
            }
        }
    }
}

struct LanguageSheet: View {
    #if os(tvOS)
        @Environment(\.locale) private var locale
        private var subtitleOff: String { locale.label("Off") }
    #else
        private let subtitleOff = "Off"
    #endif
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
                    if let session = playback.subtitles, let saved = session.saved {
                        NavigationLink("Saved subtitle") { SavedSubtitleView(session: session) }
                        row("OpenSubtitles · " + saved.option.language.uppercased(), selected: session.active != nil) {
                            session.enableSaved()
                        }
                    }
                    row(subtitleOff, selected: !playback.usingDownloadedSubtitles && ticket.captionIndex < 0) {
                        playback.changeTracks(audio: ticket.audioIndex, captions: -1)
                    }
                    ForEach(ticket.captions) { track in
                        row(track.label, selected: !playback.usingDownloadedSubtitles && track.id == ticket.captionIndex) {
                            playback.changeTracks(audio: ticket.audioIndex, captions: track.id)
                        }.accessibilityIdentifier("subtitle." + String(track.id))
                    }
                }
                #if !os(iOS)
                    Button("Done") { dismiss() }
                #endif
            }
            #if os(tvOS)
                .navigationTitle("Tracks")
            #else
                .navigationTitle(typeSize.isAccessibilitySize ? "Tracks" : "Audio & Subtitles")
            #endif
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
                    Image(systemName: "checkmark")
                        #if !os(tvOS)
                            .foregroundStyle(.tint)
                        #endif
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

            func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) {
                playback?.startingPiP(controller)
            }

            func playerViewController(_ controller: AVPlayerViewController,
                                      failedToStartPictureInPictureWithError error: any Error) {
                playback?.finishedPiP(controller)
            }

            func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
                playback?.finishedPiP(controller)
            }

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
            #if !KATER_AV_ONLY
                playback.displayController = view
            #endif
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
            view.showsPlaybackControls = playback.ticket == nil
            view.player = player
            view.allowsPictureInPicturePlayback = true
            return view
        }
        func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
            // A new AVKit controller can otherwise take focus from the live
            // picture mid-switch, consuming the next directional press.
            view.showsPlaybackControls = playback.ticket == nil
            view.view.isUserInteractionEnabled = context.environment.isEnabled
            if view.player !== player { view.player = player }
        }
        static func dismantleUIViewController(_ view: AVPlayerViewController, coordinator: Coordinator) {
            view.delegate = nil
            coordinator.observation?.invalidate()
            #if !KATER_AV_ONLY
                if let playback = coordinator.playback { playback.detachDisplay(view) }
                else { view.player = nil }
            #else
                view.player = nil
            #endif
            coordinator.playback = nil
        }
    }
#endif

#if os(macOS)
    /// Track the actual host, including a detached player that has no key focus.
    struct PlayerWindowLevel: NSViewRepresentable {
        let floating: Bool

        final class Anchor: NSView {
            var floating = false { didSet { apply() } }
            private weak var host: NSWindow?
            private var saved = NSWindow.Level.normal

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                if window !== host {
                    restore()
                    host = window
                    saved = window?.level ?? .normal
                }
                apply()
            }

            func apply() { host?.level = floating ? .floating : .normal }
            func restore() { host?.level = saved; host = nil }
        }

        func makeNSView(context: Context) -> Anchor { Anchor() }
        func updateNSView(_ view: Anchor, context: Context) { view.floating = floating }
        static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.restore() }
    }
#endif

#if os(tvOS)
    import GameController

    private enum TVVideoFocus { case backward, toggle, forward, tracks, more }

    private struct TVVideoTransport: View {
        @Environment(Playback.self) private var playback
        @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
        @FocusState.Binding var focus: TVVideoFocus?
        let initialFocus: TVVideoFocus
        let interact: () -> Void

        var body: some View {
            HStack(spacing: 44) {
                Button { playback.seek(-10); interact() } label: {
                    Label("Back 10 seconds", systemImage: "gobackward.10").frame(width: 56, height: 56)
                }.focused($focus, equals: .backward)
                Button { playback.toggle(); interact() } label: {
                    Label(playback.paused ? "Play" : "Pause", systemImage: playback.paused ? "play.fill" : "pause.fill")
                        .font(.title2.bold()).frame(width: 76, height: 76)
                }
                .focused($focus, equals: .toggle)
                .accessibilityIdentifier("playback.toggle")
                Button { playback.seek(10); interact() } label: {
                    Label("Forward 10 seconds", systemImage: "goforward.10").frame(width: 56, height: 56)
                }.focused($focus, equals: .forward)
            }
            .labelStyle(.iconOnly).playbackButtonStyle().buttonBorderShape(.circle).controlSize(.large)
            .focusSection()
            .onAppear { if !voiceOver { focus = initialFocus } }
            .onChange(of: focus) { _, value in if value != nil { interact() } }
        }
    }

    // Isolate clock updates from the focused menu and its option labels.
    private struct TVVideoTimeline: View {
        @Environment(Playback.self) private var playback
        let duration: Double

        var body: some View {
            if duration > 0 {
                let time = max(0, min(playback.seekPreview ?? playback.position, duration))
                VStack(spacing: 12) {
                    ProgressView(value: time, total: duration).tint(.white)
                        .accessibilityLabel("Playback position")
                    HStack {
                        Text(time.timestamp)
                        Spacer()
                        Text("−" + (duration - time).timestamp)
                    }.font(.callout.monospacedDigit())
                }
                .foregroundStyle(.white).shadow(color: .black, radius: 4)
            }
        }
    }

    private struct TVPlaybackOptions: View {
        @Environment(Playback.self) private var playback
        let ticket: Ticket
        @FocusState private var episodeFocused: Bool
        @FocusState private var infoFocused: Bool
        private var canBrowse: Bool {
            ticket.item.isEpisode && library.catalogue.title(for: ticket.item) != nil
        }
        @Binding var lastTrack: Int?
        @Environment(Library.self) private var library
        @Binding var browsing: Bool
        @Binding var info: Bool
        @Binding var scrubbing: Bool
        @Binding var panel: ViewingPanel?
        @AppStorage("tv.showFinishTime") private var showFinishTime = false

        var body: some View {
            VStack(alignment: .leading) {
                Text("More").font(.title2.bold()).padding(.horizontal, 34)
                List {
                    if canBrowse {
                        Button { browsing = true } label: {
                            Label("Episodes", systemImage: "list.bullet.rectangle")
                        }
                        .focused($episodeFocused)
                        .accessibilityIdentifier("playback.browse")
                        .onAppear { episodeFocused = true }
                    }
                    mediaOptions
                    Toggle("Show Finish Time", isOn: $showFinishTime)
                        .accessibilityIdentifier("playback.showFinishTime")
                    Button { info = true } label: { Label("Playback Info", systemImage: "info.circle") }
                        .focused($infoFocused)
                        .onAppear { if !canBrowse { infoFocused = true } }
                    ViewingMenu(panel: $panel)
                }
                .listStyle(.plain)
                .labelStyle(.titleOnly)
                .padding(.horizontal, 28)
            }
            .padding(.vertical, 36)
            .frame(width: 740)
            .background(Color(white: 0.095), in: RoundedRectangle(cornerRadius: 38))
            .focusSection()
        }

        @ViewBuilder private var mediaOptions: some View {
            if let session = playback.subtitles, session.saved != nil, session.active != nil || ticket.captions.isEmpty {
                Button {
                    if session.active != nil { session.useBuiltIn() } else { session.enableSaved() }
                } label: {
                    Label(session.active == nil ? "Enable Downloaded Subtitles" : "Return to Original Subtitles",
                        systemImage: session.active == nil ? "captions.bubble" : "captions.bubble.fill")
                }.accessibilityIdentifier("playback.toggleCaptions")
            } else if let first = ticket.captions.first {
                Button {
                    if ticket.captionIndex >= 0 {
                        lastTrack = ticket.captionIndex
                        playback.changeTracks(audio: ticket.audioIndex, captions: -1)
                    } else {
                        let track = ticket.captions.first(where: { $0.id == lastTrack }) ?? first
                        playback.changeTracks(audio: ticket.audioIndex, captions: track.id)
                    }
                } label: {
                    Label(ticket.captionIndex < 0 ? "Enable Subtitles" : "Disable Subtitles",
                        systemImage: ticket.captionIndex < 0 ? "captions.bubble" : "captions.bubble.fill")
                }.accessibilityIdentifier("playback.toggleCaptions")
            }
            if let chapters = playback.scenes?.chapters, !chapters.isEmpty {
                Menu {
                    ForEach(chapters) { chapter in
                        Button([chapter.seconds.timestamp, chapter.name ?? ""].joined(separator: " ")) {
                            playback.seek(to: chapter.seconds)
                        }
                    }
                } label: { Label("Chapters", systemImage: "list.bullet.rectangle") }
                .accessibilityIdentifier("playback.chapters")
            }
            if ticket.item.duration > 0 {
                Button { scrubbing = true } label: { Label("Scrub", systemImage: "dial.medium") }
                    .accessibilityIdentifier("playback.scrub")
            }
        }
    }

    private struct RemoteScrubber: View {
        @Environment(Playback.self) private var playback
        @Environment(\.dismiss) private var dismiss
        let duration: Double
        @State var time: Double
        let paused: Bool

        private func move(_ step: Double) { time = min(duration, max(0, time + step)) }

        var body: some View {
            VStack(spacing: 28) {
                Text("Scrub").font(.title2)
                ScrubPreview(seconds: time)
                ProgressView(value: min(time, duration), total: duration)
                Text("\(time.timestamp) / \(duration.timestamp)").monospacedDigit()
                Text("Circle the clickpad for one minute per turn. Press left or right to step ten seconds. Back cancels.")
                    .multilineTextAlignment(.center)
                Button("Seek Here") {
                    playback.seek(to: time)
                    dismiss()
                }
                .onMoveCommand { direction in
                    if direction == .left { move(-10) }
                    if direction == .right { move(10) }
                }
            }.frame(maxWidth: 1050)
            .onExitCommand { dismiss() }
            .onAppear { playback.setPaused(true) }
            .onDisappear { if !paused && playback.ready { playback.setPaused(false) } }
            .task {
                guard let pad = GCController.controllers().compactMap(\.microGamepad).first else { return }
                let previous = pad.reportsAbsoluteDpadValues
                pad.reportsAbsoluteDpadValues = true
                defer { pad.reportsAbsoluteDpadValues = previous }
                var wheel = JogWheel()
                while !Task.isCancelled {
                    let seconds = wheel.change(x: Double(pad.dpad.xAxis.value), y: Double(pad.dpad.yAxis.value))
                    if seconds != 0 { move(seconds) }
                    try? await Task.sleep(for: .milliseconds(32))
                }
            }
        }
    }
#endif

struct MultiviewTile: View {
    @Environment(Playback.self) private var playback

    var embedded = false

    var body: some View {
        if embedded {
            tile.frame(maxWidth: 250)
        } else {
            GeometryReader { proxy in
                tile.frame(width: min(proxy.size.width * 0.58, proxy.size.height * 0.78))
                    .padding(10)
                    .background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.horizontal)
            }
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let issue = playback.multiviewIssue {
                Text(issue).font(.callout).fixedSize(horizontal: false, vertical: true)
                Button("Dismiss") { playback.closeTile() }
            } else if let channel = playback.secondChannel {
                if let other = playback.secondPlayer {
                    VideoPlayer(player: other)
                        .allowsHitTesting(false)
                        .disabled(true)
                        .accessibilityHidden(true)
                        .aspectRatio(16 / 9, contentMode: .fit)
                } else { ProgressView("Checking provider…") }
                HStack {
                    Button { playback.selectTileAudio(second: !playback.secondAudio) } label: {
                        Image(systemName: playback.secondAudio ? "speaker.wave.2.fill" : "speaker.slash")
                    }
                    .accessibilityLabel(playback.secondAudio ? "Listen to main channel" : "Listen to second channel")
                    .disabled(playback.secondPlayer == nil)
                    Text(channel.name).font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { playback.closeTile() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close second channel")
                }
            }
        }
        #if !os(tvOS)
            .foregroundStyle(.white)
        #endif
    }
}
