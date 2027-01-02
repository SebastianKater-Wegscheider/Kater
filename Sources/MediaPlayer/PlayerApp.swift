import MediaCore
import SwiftUI

#if !KATER_MOBILE_RUNTIME
@main
#endif
struct PlayerApp: App {
    #if KATER_IOS15
        init() {
            // On iOS 15 the first multiline measurement registers typesetter defaults.
            // Do this before SwiftUI observes defaults and starts its first layout pass.
            if #unavailable(iOS 16.0) {
                let sample = NSAttributedString(string: "Kater Test", attributes: [
                    .font: UIFont.preferredFont(forTextStyle: .body), .paragraphStyle: NSParagraphStyle.default,
                ])
                _ = sample.boundingRect(with: CGSize(width: 48, height: 128),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        }
    #endif

    #if os(macOS)
        @NSApplicationDelegateAdaptor(MacLifecycle.self) private var lifecycle
        private struct ReportSheet: Identifiable {
            let id = UUID()
            let snapshot: PlaybackReport
        }
        @State private var reportSheet: ReportSheet?
        @State private var navigation = MacNavigation()
        @AppStorage(Languages.interfaceKey) private var interface = ""
        @AppStorage("mac.shortcuts") private var shortcuts = ""
        @AppStorage("mac.above") private var above = false
        // Help and commands sit outside the screen's LanguageContext. Resolve the
        // language inside each command group so a menu can be rebuilt separately.
        private var locale: Locale { Languages.locale(Languages.interface(interface)) }
        private var canBrowse: Bool {
            (playback.choice == nil || navigation.detached) && reportSheet == nil && !navigation.managing
                && library.restored && !library.selectingProfile && !library.switching
                && (!library.accounts.isEmpty || library.hasListening || library.hasMusic)
                && !library.listening.expanded && !library.music.expanded
        }
    #endif
    #if os(iOS)
        #if !KATER_IOS15
            @UIApplicationDelegateAdaptor(DownloadLifecycle.self) private var downloadLifecycle
        #endif
        // The dashboard may connect before a phone window exists.
        private let library = MobileSession.shared.library
        private let playback = MobileSession.shared.playback
    #else
        @State private var library = Library()
        @State private var playback = Playback()
    #endif
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        #if os(macOS)
            Window("Kater", id: "player") {
                screen.environment(navigation).frame(minWidth: 680, minHeight: 470)
                    .sheet(item: $reportSheet) { item in
                        ReportView(report: item.snapshot).environment(\.locale, locale)
                    }
            }
            .defaultSize(width: 1120, height: 760)
            .commands {
                CommandGroup(replacing: .help) {
                    Button(locale.label("Playback Report…")) {
                        reportSheet = ReportSheet(snapshot: playback.reportSnapshot(library: library))
                    }
                    .disabled(reportSheet != nil || NSApp?.keyWindow?.sheetParent != nil)
                }
                CommandMenu(locale.label("Go")) {
                    ForEach(Array(library.destinations.filter { $0 != .search }.enumerated()), id: \.element) { index, tab in
                        Button(locale.label(tab.rawValue)) { navigation.open(tab) }
                            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                            .disabled(!canBrowse)
                    }
                    Divider()
                    Button(locale.label("Search")) { navigation.open(.search) }
                        .keyboardShortcut("f").disabled(!canBrowse)
                }
                CommandMenu(locale.label("Playback")) {
                    if library.music.visible {
                        let music = library.music
                        Button(music.loading ? locale.label("Cancel") : music.playing ? locale.label("Pause") : locale.label("Play")) {
                            music.perform(.toggle)
                        }.keyboardShortcut("p", modifiers: [.command, .option])
                        Button(locale.label("Previous Track")) { music.previous() }
                            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                        Button(locale.label("Next Track")) { music.next() }
                            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                            .disabled(!music.canAdvance)
                        Divider()
                    }
                    Button(navigation.detached ? locale.label("Return to Main Window") : locale.label("Open in Separate Window")) {
                        if navigation.detached {
                            navigation.dock()
                        } else {
                            navigation.present(playback, library: library, compact: false)
                        }
                    }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(playback.choice == nil)
                    Button(navigation.mini ? locale.label("Expand Player") : locale.label("Mini Player")) {
                        navigation.present(playback, library: library, compact: !navigation.mini)
                    }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(playback.choice == nil)
                    Divider()
                    let inactive = navigation.detached && !navigation.videoKey
                    Button(playback.paused ? locale.label("Play") : locale.label("Pause")) { playback.toggle() }
                        .keyboardShortcut(MacAction.play.key(shortcuts), modifiers: []).disabled(inactive || !playback.ready)
                    Button(locale.label("Back 10 Seconds")) { playback.seek(-10) }
                        .keyboardShortcut(MacAction.back.key(shortcuts), modifiers: []).disabled(inactive || playback.ticket == nil)
                    Button(locale.label("Forward 10 Seconds")) { playback.seek(10) }
                        .keyboardShortcut(MacAction.forward.key(shortcuts), modifiers: []).disabled(inactive || playback.ticket == nil)
                    Button(locale.label("Previous Channel")) { playback.step(forward: false, in: library) }
                        .keyboardShortcut(MacAction.previous.key(shortcuts), modifiers: []).disabled(inactive || !playback.canStep)
                    Button(locale.label("Next Channel")) { playback.step(forward: true, in: library) }
                        .keyboardShortcut(MacAction.next.key(shortcuts), modifiers: []).disabled(inactive || !playback.canStep)
                    Button(locale.label("Last Channel")) { playback.returnToPrevious(in: library) }
                        .keyboardShortcut(MacAction.last.key(shortcuts), modifiers: [])
                        .disabled(inactive || playback.choice?.isLive != true || playback.previousChannelID == nil)
                    Toggle(locale.label("Keep Player on Top"), isOn: $above)
                    Button(locale.label("Full Screen")) { NSApp.keyWindow?.toggleFullScreen(nil) }
                        .keyboardShortcut(MacAction.full.key(shortcuts), modifiers: []).disabled(inactive || !playback.ready)
                    Button(locale.label("Close Player")) { playback.stop() }
                        .keyboardShortcut(.escape, modifiers: []).disabled(inactive || playback.choice == nil)
                }
            }
        #else
            WindowGroup { screen }
        #endif
    }

    fileprivate static func connect(_ playback: Playback, to library: Library) {
        playback.library = library
        #if !KATER_IOS15
            library.music.video = playback
        #endif
        #if !os(tvOS)
            library.notificationText = { Languages.current.label($0) }
            #if !KATER_IOS15
            CurrentTitleIntent.player = playback
            CurrentTitleIntent.library = library
            #endif
        #endif
        playback.traktLookup = { [weak library] film in
            guard let library, let title = library.traktTitle(film) else { return nil }
            return (library.trakt, title)
        }
        playback.fileProgress = { [weak library] file, seconds in library?.recordFile(file, seconds: seconds) }
        playback.history = { [weak library] film in library?.history(for: film) }
        playback.markerIDs = { [weak library] film in
            library?.discovery.metadata[film.scopedTitleID]?.providerIDs ?? [:]
        }
        playback.owner = { [weak library] film in library?.account(for: film) }
        playback.following = { [weak library] film in library?.catalogue.following(film) }
        playback.didStop = { [weak library] item in
            guard let history = library?.history(for: item), let account = library?.account(for: item) else { return }
            Task {
                await history.flush()
                if library?.history(for: item) === history {
                    await library?.refresh(connection: account.id, resumeOnly: true, stopped: item.itemID)
                    if library?.history(for: item) === history { await library?.updateHome(for: account) }
                }
            }
        }
        playback.savedSpeed = { [weak library] film in library?.shelf(for: film)?.speed(for: film) ?? 1 }
        playback.didChangeSpeed = { [weak library] film, rate in library?.rememberSpeed(film, rate: rate) }
        playback.savedAudioDelay = { [weak library] ticket in library?.shelf(for: ticket.item)?.audioDelay(for: ticket) ?? 0 }
        playback.didChangeAudioDelay = { [weak library] ticket, value in library?.rememberAudioDelay(ticket, value: value) }
        playback.savedLiveDelay = { [weak library] id in library?.live.audioDelay(for: id) ?? 0 }
        playback.didChangeLiveDelay = { [weak library] id, delay in
            library?.updateLive { $0.setAudioDelay(delay, for: id) }
        }
        playback.subtitleStorage = { [weak library] ticket in
            guard let library else { return nil }
            let persistent = library.account(for: ticket.item).map { !library.isTemporary($0.id) } ?? true
            return (library.subtitleVault, persistent)
        }
        playback.savedDelay = { [weak library] ticket in library?.shelf(for: ticket.item)?.subtitleDelay(for: ticket) ?? 0 }
        playback.didChangeDelay = { [weak library] ticket, value in library?.rememberDelay(ticket, value: value) }
        playback.didTune = { [weak library] channel in library?.recordTune(channel) }
        playback.didStart = { [weak library] film in
            library?.dismiss(film, hidden: false)
            library?.recordViewing(film)
        }
        playback.preferences = { [weak library] film in library?.preferences(for: film) }
        playback.preferredVersion = { [weak library] film in library?.shelf(for: film)?.selectedVersions?[film.itemID] }
        playback.didSelectVersion = { [weak library] ticket in library?.rememberVersion(ticket) }
        playback.didSelectTracks = { [weak library] ticket, changedAudio in
            library?.remember(ticket, changedAudio: changedAudio)
        }
    }

    @ViewBuilder private var content: some View {
        #if KATER_IOS15
        TouchRoot(library: library, playback: playback)
            .touchReviewSize()
            .task {
                #if DEBUG && targetEnvironment(simulator)
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--local-fixtures"), args.contains("--muted") { playback.player.isMuted = true }
                #endif
                await MobileSession.shared.restore()
            }
        #else
        Root()
            #if os(tvOS)
                .modifier(TVTopShelf())
            #endif
            .modifier(LanguageContext()).environment(library).environment(playback)
            .task {
                #if os(macOS)
                    lifecycle.playback = playback
                    lifecycle.library = library
                #endif
                #if DEBUG && (os(macOS) || targetEnvironment(simulator))
                    if ProcessInfo.processInfo.arguments.contains("--local-fixtures"),
                        ProcessInfo.processInfo.arguments.contains("--muted")
                    {
                        playback.player.isMuted = true
                    }
                #endif
                #if DEBUG && targetEnvironment(simulator)
                    let options = ProcessInfo.processInfo.arguments
                    if let index = options.firstIndex(of: "--rejected-playback"), index + 1 < options.count {
                        try? await library.installRejectedPlayback(playback, scenario: options[index + 1])
                        return
                    }
                #endif
                #if os(iOS)
                    await MobileSession.shared.restore()
                #else
                    Self.connect(playback, to: library)
                    await library.restore()
                #endif
                #if DEBUG && targetEnvironment(simulator)
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--local-fixtures"), args.contains("--playback-check") {
                        await SimulatorChecks(library: library, playback: playback).run(
                            origin: args.contains("--origin"))
                    }
                #endif
            }
        #endif
    }

    var screen: some View {
        content
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    if library.restored { library.removeTMDBMatches() }
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    if library.restored, playback.choice == nil {
                        #if !os(tvOS)
                            if library.downloadHome != .normal && !library.listening.playing {
                                await library.retryUnavailableSources(automatic: true)
                            }
                        #endif
                        library.trakt.retry()
                        await library.refreshDueGuides()
                    }
                    if library.restored, playback.choice == nil, !library.resolving {
                        for (id, journal) in library.journals where journal.needsRetry && library.failures[id] != .rejected {
                            await library.refresh(connection: id, resumeOnly: true)
                        }
                    }
                }
            }
            #if KATER_IOS15
            .onChange(of: phase) { state in
                updatePhase(active: state == .active, state: state)
            }
            #else
            .onChange(of: phase, initial: true) { previous, state in
                updatePhase(active: state == .active && previous != state, state: state)
            }
            #endif
    }

    private func updatePhase(active: Bool, state: ScenePhase) {
        #if os(tvOS)
            if state == .active { playback.setVideoBackgrounded(false) }
            if state == .background { playback.setVideoBackgrounded(true) }
        #endif
        if state == .background {
            library.setServerForeground(false)
            library.listening.checkpoint()
            #if !KATER_IOS15
                library.music.checkpoint()
            #endif
        }
        if state == .active { library.setServerForeground(true) }
        if active, library.restored {
            #if DEBUG && targetEnvironment(simulator)
                // The recovery fixture has no server credentials. An activation
                // refresh would reject the deliberately unaffected peer too.
                if ProcessInfo.processInfo.arguments.contains("--rejected-playback") { return }
            #endif
            library.refreshOnReturn(resumeOtherServers: playback.choice == nil)
            if library.hasListening, library.listening.current == nil {
                Task { await library.listening.refresh(force: true) }
            }
        }
    }
}

#if os(iOS) && !KATER_IOS15
    @MainActor
    final class DownloadLifecycle: NSObject, UIApplicationDelegate {
        func application(_ application: UIApplication,
            didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
            BackgroundDownloads.reconnect()
            return true
        }

        func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
            completionHandler: @escaping () -> Void) {
            BackgroundDownloads.handleEvents(identifier, completionHandler: completionHandler)
        }
    }
#endif

#if os(macOS)
    @MainActor
    final class MacLifecycle: NSObject, NSApplicationDelegate {
        weak var playback: Playback?
        weak var library: Library?
        private var quitting = false

        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            guard !quitting else { return .terminateLater }
            quitting = true
            // Give an acknowledged stop priority over session revocation, with a bound for offline servers.
            Task {
                await library?.music.suspend()
                await library?.listening.suspend()
                await playback?.finish()
                await library?.endTemporarySessions()
                finishTermination()
            }
            Task {
                try? await Task.sleep(for: .seconds(4))
                finishTermination()
            }
            return .terminateLater
        }

        private func finishTermination() {
            guard quitting else { return }
            quitting = false
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }
#endif

#if os(iOS)
    @MainActor
    final class MobileSession {
        static let shared = MobileSession()
        let library = Library()
        let playback = Playback()
        private var restoration: Task<Void, Never>?

        private init() {
            PlayerApp.connect(playback, to: library)
        }

        func restore() async {
            if restoration == nil {
                restoration = Task { await library.restore() }
            }
            await restoration?.value
        }
    }
#endif

#if !os(tvOS) && !KATER_IOS15
    import AppIntents

    struct CurrentTitleIntent: AppIntent {
        static let title: LocalizedStringResource = "Get Current Kater Title"
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
        @MainActor static weak var player: Playback?
        @MainActor static weak var library: Library?

        @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
            guard let library = Self.library, let player = Self.player,
                library.restored, !library.selectingProfile, !library.switching, !library.profile.protected,
                UserDefaults.standard.bool(forKey: "playback.shareCurrentTitle"), player.ready,
                let choice = player.choice else { return .result(value: "") }
            return .result(value: choice.title)
        }
    }
#endif
