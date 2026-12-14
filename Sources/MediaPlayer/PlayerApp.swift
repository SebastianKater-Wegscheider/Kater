import MediaCore
import SwiftUI

@main
struct PlayerApp: App {
    #if os(macOS)
        @NSApplicationDelegateAdaptor(MacLifecycle.self) private var lifecycle
        private struct ReportSheet: Identifiable {
            let id = UUID()
            let snapshot: PlaybackReport
        }
        @State private var reportSheet: ReportSheet?
        @State private var navigation = MacNavigation()
        private var canBrowse: Bool {
            (playback.choice == nil || navigation.detached) && reportSheet == nil && !navigation.managing
                && !library.accounts.isEmpty
        }
    #endif
    #if os(iOS)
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
                    .sheet(item: $reportSheet) { item in ReportView(report: item.snapshot) }
            }
            .defaultSize(width: 1120, height: 760)
            .commands {
                CommandGroup(replacing: .help) {
                    Button("Playback Report…") {
                        reportSheet = ReportSheet(snapshot: playback.reportSnapshot(library: library))
                    }.disabled(reportSheet != nil || NSApp?.keyWindow?.sheetParent != nil)
                }
                CommandMenu("Go") {
                    Button("Home") { navigation.open(.home) }
                        .keyboardShortcut("1").disabled(!canBrowse)
                    Button("Library") { navigation.open(.library) }
                        .keyboardShortcut("2").disabled(!canBrowse)
                    Button("Live TV") { navigation.open(.live) }
                        .keyboardShortcut("3").disabled(!canBrowse)
                    Divider()
                    Button("Search") { navigation.open(.search) }
                        .keyboardShortcut("f").disabled(!canBrowse)
                }
                CommandMenu("Playback") {
                    Button(navigation.detached ? "Return to Main Window" : "Open in Separate Window") {
                        if navigation.detached {
                            navigation.dock()
                        } else {
                            navigation.present(playback, library: library, compact: false)
                        }
                    }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(playback.choice == nil)
                    Button(navigation.mini ? "Expand Player" : "Mini Player") {
                        navigation.present(playback, library: library, compact: !navigation.mini)
                    }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(playback.choice == nil)
                    Divider()
                    let inactive = navigation.detached && !navigation.videoKey
                    Button(playback.paused ? "Play" : "Pause") { playback.toggle() }
                        .keyboardShortcut(.space, modifiers: []).disabled(inactive || !playback.ready)
                    Button("Back 10 Seconds") { playback.seek(-10) }
                        .keyboardShortcut(.leftArrow, modifiers: []).disabled(inactive || playback.ticket == nil)
                    Button("Forward 10 Seconds") { playback.seek(10) }
                        .keyboardShortcut(.rightArrow, modifiers: []).disabled(inactive || playback.ticket == nil)
                    Button("Previous Channel") { playback.step(forward: false, in: library) }
                        .keyboardShortcut(.upArrow, modifiers: []).disabled(inactive || !playback.canStep)
                    Button("Next Channel") { playback.step(forward: true, in: library) }
                        .keyboardShortcut(.downArrow, modifiers: []).disabled(inactive || !playback.canStep)
                    Button("Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }
                        .keyboardShortcut("f", modifiers: []).disabled(inactive || !playback.ready)
                    Button("Close Player") { playback.stop() }
                        .keyboardShortcut(.escape, modifiers: []).disabled(inactive || playback.choice == nil)
                }
            }
        #else
            WindowGroup { screen }
        #endif
    }

    fileprivate static func connect(_ playback: Playback, to library: Library) {
        playback.history = { [weak library] in library?.history }
        playback.following = { [weak library] film in library?.catalogue.following(film) }
        playback.didStop = { [weak library] item in
            guard let history = library?.history else { return }
            Task {
                await history.flush()
                if library?.history === history {
                    await library?.refresh(.jellyfin, resumeOnly: true, stopped: item)
                    if library?.history === history { await library?.updateHome() }
                }
            }
        }
        playback.preferences = { [weak library] film in library?.preferences(for: film) }
        playback.preferredVersion = { [weak library] film in library?.shelves[.jellyfin]?.selectedVersions?[film.itemID] }
        playback.didSelectVersion = { [weak library] ticket in library?.rememberVersion(ticket) }
        playback.didSelectTracks = { [weak library] ticket in library?.remember(ticket) }
    }

    var screen: some View {
        Root().modifier(LanguageContext()).environment(library).environment(playback)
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
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    if library.restored, playback.choice == nil {
                        await library.refreshDueGuides()
                    }
                    if library.restored, playback.choice == nil, library.history?.needsRetry == true,
                        library.issues[.jellyfin] != .rejected, !library.resolving
                    {
                        await library.refresh(.jellyfin, resumeOnly: true)
                    }
                }
            }
            .onChange(of: phase) { _, state in
                if state == .active, library.restored, playback.choice == nil {
                    Task { await library.refresh(.jellyfin, resumeOnly: true) }
                }
            }
    }
}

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
            playback.library = library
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
