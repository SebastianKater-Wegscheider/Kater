#if os(iOS)
    import AVKit
    import MediaPlayer
    import MediaCore
    import SwiftUI

    #if !KATER_IOS15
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
        @Binding var stationFilter: PortraitChannelFilter
        @AppStorage("caption.position") private var captionPosition = "bottom"
        @State private var picture = MobilePicture()
        @State private var fill = false
        @State private var visible = true
        @State private var interaction = 0
        @State private var preview: Double?
        @State private var info = false
        @State private var timing = false
        @State private var locked = false
        @State private var initialBrightness: CGFloat?
        @State private var windowScene: UIWindowScene?
        @State private var enteredFullScreen = false
        @State private var rotationDenied = false
        @GestureState private var holding = false

        private var shown: Bool { !locked && (portrait || visible || voiceOver || browsing || preview != nil || !playback.ready) }
        private var showTransport: Bool { presented && (playback.ready || playback.canStep) }
        private var compact: Bool { height == .compact }
        private var fade: Animation? { reduced ? nil : .easeInOut(duration: 0.18) }
        private var actionFade: Animation? { reduced ? nil : .easeInOut(duration: 0.22) }
        private var hasTimeline: Bool { playback.ticket != nil && playback.choice?.isLive != true }

        static func usesPortraitControls(_ height: UserInterfaceSizeClass?) -> Bool {
            UIDevice.current.userInterfaceIdiom == .phone && height == .regular
        }

        private var portrait: Bool { Self.usesPortraitControls(height) }

        // Keep one player layer alive through rotation and PiP. In portrait only the
        // picture and subtitles occupy the video rectangle, even with controls locked.
        var body: some View {
            GeometryReader { area in
                layout(in: area.size)
                    .onChange(of: area.size.width) { _, _ in
                        // iPad can keep the same size class through rotation.
                        // Give visible channel controls their full timeout in the new layout.
                        if playback.canStep && visible { reveal() }
                    }
            }
            .background(Color.black.ignoresSafeArea())
            .foregroundStyle(.white).tint(.white)
            .animation(fade, value: shown)
            .statusBarHidden(!shown && !portrait)
            .sheet(isPresented: $info) { PlaybackDetails().preferredColorScheme(.dark) }
            .onChange(of: info) { _, _ in reveal() }
            .persistentSystemOverlays(shown || portrait ? .automatic : .hidden)
            .accessibilityAction(.escape) {
                if timing { timing = false } else { playback.stop() }
            }
            .onChange(of: timing) { _, _ in reveal() }
            .onChange(of: holding) { _, value in playback.holdForDoubleSpeed(value && !locked) }
            .onDisappear { playback.holdForDoubleSpeed(false) }
            .onChange(of: presented) { _, shown in if shown { reveal() } }
            .onChange(of: scene) { _, phase in
                preview = nil
                if phase == .active { reveal() } else { playback.holdForDoubleSpeed(false) }
            }
            .alert("Couldn’t rotate the video", isPresented: $rotationDenied) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again or turn your iPhone.")
            }
            .onChange(of: height) { _, _ in
                if portrait { enteredFullScreen = false }
                preview = nil
                reveal()
            }
            .onChange(of: playback.startedAt) { _, _ in
                timing = false
                preview = nil
                reveal()
            }
            .onChange(of: playback.ready, initial: true) { _, ready in
                if !ready { timing = false }
                if ready {
                    reveal()
                }
            }
            .onChange(of: playback.paused) { _, _ in reveal() }
            .onChange(of: browsing) { _, _ in
                preview = nil
                reveal()
            }
            .onChange(of: playback.canPlayNext) { _, next in
                if next && playback.skipMarker == nil { reveal() }
            }
            .task(id: interaction) {
                guard !portrait, playback.ready, !playback.paused, !browsing, !voiceOver else { return }
                // A native menu still needs its presenting control while the viewer chooses.
                repeat {
                    try? await Task.sleep(for: .seconds(5))
                    if Task.isCancelled { return }
                } while windowScene?.keyWindow?.rootViewController?.presentedViewController != nil
                guard !Task.isCancelled, !playback.paused, !browsing, !voiceOver, preview == nil else { return }
                visible = false
            }
            .onDisappear {
                playback.player.defaultRate = 1
                // Restore the guide only when the viewer entered landscape with our button.
                if enteredFullScreen && compact {
                    windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
                }
            }
        }

        private func layout(in available: CGSize) -> some View {
            let showChannels = portrait && playback.canBrowsePortraitChannels
            // Leave room for a result and a visible picture above the software keyboard.
            let compactSearch = showChannels && stationFilter.showingSearch && available.height < 550
            // Keep the picture and list still when a channel changes aspect ratio.
            let videoHeight = showChannels
                ? min(available.width * 9 / 16, max(0, available.height - (compactSearch ? 300 : 420)))
                : portraitHeight(in: available)
            let remaining: CGFloat = available.height - videoHeight
            let headerHeight: CGFloat = showChannels ? (compactSearch ? 64 : 150) : min(210, max(120, remaining * 0.41))
            return VStack(spacing: 0) {
                if portrait {
                    Group {
                        if compactSearch {
                            if locked { unlockButton }
                            else if presented { top.padding(.horizontal, 20) }
                        } else {
                            portraitHeader
                        }
                    }
                    .frame(height: headerHeight)
                    .allowsHitTesting(!timing).accessibilityHidden(timing)
                }
                pictureAndGestures
                    .frame(height: portrait ? videoHeight : nil)
                    // Keep the swipe on the stable picture, including while the
                    // transport fades in or out above it on iPad and in landscape.
                    .simultaneousGesture(channelSwipe(width: available.width),
                        isEnabled: presented && playback.canStep && !locked && !timing && !browsing && !voiceOver)
                if portrait {
                    if timing {
                        LiveTimingPanel(presented: $timing).frame(maxHeight: .infinity)
                    } else if showChannels && !locked {
                        VStack(spacing: 0) {
                            if playback.fallback != nil || playback.reportFailed { footer }
                            if compactSearch && showTransport { transport } else { portraitTransport }
                        }
                        .padding(.horizontal, 22).padding(.top, 8)
                        PortraitChannelList(filter: $stationFilter)
                    } else {
                        portraitControls
                    }
                }
            }
            .frame(width: available.width, height: available.height)
        }

        private func channelSwipe(width: CGFloat) -> some Gesture {
            DragGesture(minimumDistance: 18).onEnded { drag in
                guard let direction = ChannelSwipe(
                    startX: drag.startLocation.x, width: width,
                    horizontal: drag.translation.width, vertical: drag.translation.height)
                else { return }
                playback.step(forward: direction == .next, in: library)
                reveal()
            }
        }

        private var pictureAndGestures: some View {
            ZStack {
                if let mpv = playback.mpv {
                    mpv.video(fill: fill).ignoresSafeArea(edges: portrait ? [] : .all).accessibilityHidden(true)
                } else {
                    MobileVideo(picture: picture, fill: fill)
                        .ignoresSafeArea(edges: portrait ? [] : .all).accessibilityHidden(true)
                }
                GeometryReader { area in
                    Color.clear.contentShape(Rectangle())
                        .background(PlayerSceneReader { if windowScene !== $0 { windowScene = $0 } })
                        .onTapGesture(count: 2, coordinateSpace: .local) { point in
                            if playback.ticket != nil, point.x < area.size.width * 0.3 { playback.seek(-10) }
                            else if playback.ticket != nil, point.x > area.size.width * 0.7 { playback.seek(10) }
                            else { fill.toggle() }
                        }
                        .onTapGesture {
                            preview = nil
                            guard !portrait else { return }
                            if visible { visible = false } else { reveal() }
                        }
                        .simultaneousGesture(MagnifyGesture().onEnded { value in fill = value.magnification > 1 })
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).sequenced(before: DragGesture(minimumDistance: 0))
                            .updating($holding) { value, state, _ in
                                if case .second(true, _) = value { state = true }
                            })
                        .simultaneousGesture(DragGesture(minimumDistance: 18).onChanged { drag in
                            guard let screen = windowScene?.screen, drag.startLocation.x < area.size.width * 0.2,
                                abs(drag.translation.height) > abs(drag.translation.width) else { return }
                            if initialBrightness == nil { initialBrightness = screen.brightness }
                            let change = drag.translation.height / max(120, area.size.height * 0.7)
                            screen.brightness = min(1, max(0.03, (initialBrightness ?? screen.brightness) - change))
                        }.onEnded { _ in initialBrightness = nil })
                        .accessibilityHidden(true)
                    if !portrait && shown && !timing {
                        let length = min(170, max(90, area.size.height - 185))
                        VolumeSlider().frame(width: length, height: 36)
                            .rotationEffect(.degrees(-90)).frame(width: 40, height: length)
                            .position(x: area.size.width - 30, y: area.size.height / 2)
                            .accessibilityLabel("Volume")
                    }
                }
                .allowsHitTesting(!locked && !timing)
                .ignoresSafeArea(edges: portrait ? [] : .all)
                if portrait {
                    if let text = playback.displayedCaption, playback.ready {
                        StyledCaption(text: text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, captionPosition == "raised" ? 36 : 8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: captionPosition == "top" ? .top : .bottom)
                            .allowsHitTesting(false)
                    }
                } else if timing {
                    LiveTimingPanel(presented: $timing)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    overlayControls
                }
            }
            .overlay(alignment: compact ? .leading : .top) {
                if !portrait, let preview, playback.scenes?.preview(at: preview) != nil || playback.scenes?.chapter(at: preview)?.name != nil {
                    ScrubPreview(seconds: preview).id(playback.startedAt)
                        .frame(maxWidth: compact ? 174 : 280)
                        .padding(.top, compact ? 0 : 86)
                        .padding(.leading, compact ? 8 : 0)
                        .allowsHitTesting(false)
                }
            }
        }

        @ViewBuilder private var overlayControls: some View {
            if shown {
                LinearGradient(
                    colors: [.black.opacity(0.52), .clear, .clear, .black.opacity(0.62)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea(edges: portrait ? [] : .all).allowsHitTesting(false)
            }
            VStack(spacing: compact ? 4 : 12) {
                if presented && shown { top }
                if captionPosition == "top", let text = playback.displayedCaption, playback.ready {
                    StyledCaption(text: text)
                }
                Spacer(minLength: 0)
                if shown { bottomCaption }
                // Leave captions at the bottom when only the episode action is visible.
                if shown || (hasTimeline && presented && !locked) {
                    footer.fixedSize(horizontal: false, vertical: true)
                        .frame(height: shown ? nil : 0, alignment: .bottom)
                }
                if !shown { bottomCaption }
            }
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 6 : 12)
            // A cancelled drag must never remove pause, skip or close from the hierarchy.
            if showTransport && shown { transport }
            if locked {
                unlockButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding()
            }
            if holding && playback.ticket != nil && !locked {
                Text("2×").font(.headline).padding().glassEffect()
                    .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
            }
        }

        @ViewBuilder private var bottomCaption: some View {
            if captionPosition != "top", let text = playback.displayedCaption, playback.ready {
                StyledCaption(text: text).padding(.bottom, captionPosition == "raised" ? 48 : 0)
            }
        }

        private var unlockButton: some View {
            Button {
                locked = false
                reveal()
            } label: {
                Label("Unlock Controls", systemImage: "lock.open").padding(14)
            }.glassEffect(.regular.interactive(), in: Capsule())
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
                            if !portrait || !playback.canBrowsePortraitChannels { browse("Channels") }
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
                if UIDevice.current.userInterfaceIdiom == .phone,
                    let channel = playback.displayedChannel, channel.replayTitle == nil {
                    fullScreenButton
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .font(.system(size: 19, weight: .semibold)).labelStyle(.iconOnly)
        }

        private var fullScreenButton: some View {
            Button {
                reveal()
                guard let windowScene else {
                    rotationDenied = true
                    return
                }
                let entering = portrait
                if entering { enteredFullScreen = true }
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: entering ? .landscape : .portrait)) { _ in
                    if entering { enteredFullScreen = false }
                    rotationDenied = true
                }
            } label: {
                Image(systemName: portrait ? "arrow.down.left.and.arrow.up.right" : "arrow.up.right.and.arrow.down.left")
                    .frame(width: 48, height: 48).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel(portrait ? "Full Screen" : "Exit Full Screen")
            .accessibilityIdentifier("playback.fullScreen")
        }

        private func browse(_ title: LocalizedStringKey) -> some View {
            Button {
                browsing = true
            } label: {
                Label(title, systemImage: "list.bullet.rectangle").frame(width: 46, height: 48).contentShape(
                    Rectangle())
            }.accessibilityIdentifier("playback.browse")
        }

        private var options: some View {
            PlaybackOptions(
                timing: $timing, info: $info, panel: $panel, locked: $locked, fill: $fill,
                picture: picture, visible: $visible, interaction: $interaction,
                portrait: portrait, browsing: $browsing)
        }

        // Keep the menu independent of frequent updates to the video and transport.
        private struct PlaybackOptions: View {
            @Environment(Playback.self) private var playback
            @Environment(Library.self) private var library
            @Binding var timing: Bool
            @Binding var info: Bool
            @Binding var panel: ViewingPanel?
            @Binding var locked: Bool
            @Binding var fill: Bool
            let picture: MobilePicture
            @Binding var visible: Bool
            @Binding var interaction: Int
            let portrait: Bool
            @Binding var browsing: Bool

            private func reveal() {
                interaction += 1
                visible = true
            }

            var body: some View {
                Menu {
                    if portrait, playback.canBrowsePortraitChannels, let channel = playback.displayedChannel,
                        library.stations[channel.id]?.catchUp != nil {
                        Button("Catch Up") { browsing = true }
                    }
                    LiveTimingAction(presented: $timing)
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
                }
                .tint(.primary)
                .accessibilityIdentifier("playback.options")
            }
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
                // Keep the adjacent channel targets in place while the video opens.
                Button {
                    playback.toggle()
                    reveal()
                } label: {
                    ZStack {
                        if playback.ready {
                            Label(playback.paused ? "Play" : "Pause", systemImage: playback.paused ? "play.fill" : "pause.fill")
                                .font(.system(size: 28, weight: .bold))
                        } else {
                            ProgressView()
                        }
                    }.frame(width: 52, height: 52)
                }
                .disabled(!playback.ready)
                .accessibilityHidden(!playback.ready)
                .accessibilityIdentifier("playback.toggle")
                step(true)
            }
            .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
        }

        @ViewBuilder private func step(_ forward: Bool) -> some View {
            if playback.ticket != nil || playback.canStep {
                let live = playback.canStep
                let label: LocalizedStringKey =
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

        @ViewBuilder private var nowPlayingTitle: some View {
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
                LiveTitle(channel: playback.pendingChannel ?? channel)
                FinishTime()
            case nil: EmptyView()
            }
        }

        private func portraitHeight(in size: CGSize) -> CGFloat {
            let frame = playback.player.currentItem?.presentationSize ?? .zero
            let ratio = frame.width > 0 && frame.height > 0 ? frame.height / frame.width : 9.0 / 16.0
            return min(size.width * ratio, max(0, size.height - 330))
        }

        private var portraitHeader: some View {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .trailing) {
                    if locked { unlockButton }
                    else if presented { top }
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .trailing)
                Spacer(minLength: 0)
                if let preview, playback.scenes?.preview(at: preview) != nil
                    || playback.scenes?.chapter(at: preview)?.name != nil {
                    // Do not move the slider under the viewer's finger while the image loads.
                    ViewThatFits(in: .vertical) {
                        ScrubPreview(seconds: preview).id(playback.startedAt).fixedSize(horizontal: false, vertical: true)
                        Text(preview.timestamp).monospacedDigit().font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    // Keep the combined programme announcement inside its own row.
                    // Otherwise its accessibility frame can cover the Close button.
                    portraitTitle.accessibilityElement(children: .contain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.vertical, 6)
        }

        private var portraitTitle: some View {
            HStack(spacing: 12) {
                if playback.choice?.isLive == true {
                    nowPlayingTitle
                } else {
                    VStack(alignment: .leading, spacing: 3) { nowPlayingTitle }
                        .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
                if holding && playback.ticket != nil && !locked {
                    Text("2×").font(.headline)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }

        @ViewBuilder private var portraitTransport: some View {
            if showTransport {
                transport
                HStack(spacing: 14) {
                    Image(systemName: "speaker.fill").accessibilityHidden(true)
                    VolumeSlider(centerTrack: true).frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel("Volume")
                    Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.top, playback.canBrowsePortraitChannels ? 0 : 8)
            }
        }

        private var portraitControls: some View {
            GeometryReader { space in
                if !locked {
                    ScrollView {
                        VStack(spacing: 12) {
                            if playback.secondChannel != nil || playback.multiviewIssue != nil {
                                MultiviewTile(embedded: true)
                            }
                            footer
                            portraitTransport
                        }
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }

        private var episodeActions: some View {
            let marker = playback.skipMarker
            let canAdvance = playback.canPlayNext
            let countdown = portrait && presented && panel == nil && !browsing && !info ? playback.creditsNext : nil
            // Only the overlay changes size. The centred transport never measures the buttons.
            return Color.clear.frame(height: 56)
                .allowsHitTesting(false)
                .overlay(alignment: .trailing) {
                    HStack(spacing: 10) {
                        if let marker {
                            Button(marker.skipLabel) {
                                playback.skip(marker)
                                if shown { reveal() }
                            }
                            .buttonStyle(.glass)
                            .accessibilityIdentifier("playback.skip")
                            .id(marker.kind)
                            .transition(.opacity)
                        }
                        if canAdvance {
                            Button {
                                playback.playNextNow()
                            } label: {
                                let next = Label("Next Episode", systemImage: "forward.end.fill")
                                if marker == nil { next } else { next.labelStyle(.iconOnly) }
                            }
                            .buttonStyle(.glass)
                            .accessibilityIdentifier("playback.next")
                            .transition(.opacity)
                        }
                        if let countdown {
                            NextActions(film: countdown, credits: true).id(countdown.id)
                                .transition(.opacity)
                        }
                    }
                    .controlSize(.large)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .animation(actionFade, value: marker)
                .animation(actionFade, value: canAdvance)
                .animation(actionFade, value: countdown?.id)
        }

        private var footer: some View {
            VStack(alignment: .leading, spacing: 6) {
                if shown, let fallback = playback.fallback { Text(locale.label(fallback)).font(.footnote) }
                if shown && playback.reportFailed { Text("Progress hasn’t synced.").font(.footnote) }
                HStack(spacing: 12) {
                    if !portrait {
                        nowPlayingTitle
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(shown ? 1 : 0)
                            .accessibilityHidden(!shown)
                            .allowsHitTesting(shown)
                    }
                    if hasTimeline {
                        episodeActions.frame(maxWidth: portrait ? .infinity : 320)
                    }
                }
                if let duration = playback.ticket?.item.duration, duration > 0, duration.isFinite {
                    let time = min(max(preview ?? playback.seekPreview ?? playback.position, 0), duration)
                    HStack(spacing: 12) {
                        // Reserve both timestamps' widest form, even when a minute digit drops.
                        Text(duration.timestamp).hidden()
                            .overlay(alignment: .leading) { Text(time.timestamp) }
                            .fixedSize()
                        PlaybackSlider(value: time, duration: duration) { value in
                            preview = value
                            if value == nil { reveal() }
                        } commit: { target in
                            playback.seek(to: target)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel("Playback position").accessibilityValue(time.timestamp)
                        Text("−" + duration.timestamp).hidden()
                            .overlay(alignment: .trailing) { Text("−" + (duration - time).timestamp) }
                            .fixedSize()
                    }
                    .font(.caption.monospacedDigit().weight(.medium))
                    .opacity(shown ? 1 : 0)
                    .accessibilityHidden(!shown)
                    .allowsHitTesting(shown)
                }
            }
            .shadow(color: .black.opacity(0.85), radius: 4)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    #endif

    struct VolumeSlider: UIViewRepresentable {
        var centerTrack = false

        final class Control: MPVolumeView {
            var centerTrack = false
            var slider: UISlider? { subviews.first { $0 is UISlider } as? UISlider }

            override func layoutSubviews() {
                super.layoutSubviews()
                // MPVolumeView can place its track above the centre of the portrait speaker row.
                guard centerTrack, let slider else { return }
                let track = slider.trackRect(forBounds: slider.bounds)
                guard !track.isEmpty else { return }
                let offset = bounds.midY - slider.convert(track, to: self).midY
                if offset != 0 { slider.center.y += offset }
            }
        }

        func makeUIView(context: Context) -> Control {
            Control()
        }
        func updateUIView(_ uiView: Control, context: Context) {
            uiView.centerTrack = centerTrack
            // The adjustable element is the UIKit slider, not its SwiftUI container.
            uiView.slider?.accessibilityLabel = context.environment.locale.label("Volume")
        }
    }

    struct PlayerSceneReader: UIViewRepresentable {
        let update: @MainActor (UIWindowScene) -> Void
        func makeUIView(context: Context) -> UIView { UIView() }
        func updateUIView(_ view: UIView, context: Context) {
            Task { @MainActor in
                if let scene = view.window?.windowScene { update(scene) }
            }
        }
    }

    #if !KATER_IOS15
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
#endif
