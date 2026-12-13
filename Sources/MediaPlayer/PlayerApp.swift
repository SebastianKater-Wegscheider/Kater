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
    #endif
    @State private var library = Library()
    @State private var playback = Playback()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        #if os(macOS)
            Window("Player", id: "player") {
                screen.frame(minWidth: 680, minHeight: 470)
                    .sheet(item: $reportSheet) { item in ReportView(report: item.snapshot) }
            }
            .defaultSize(width: 1120, height: 760)
            .commands {
                CommandGroup(replacing: .help) {
                    Button("Playback Report…") {
                        reportSheet = ReportSheet(snapshot: playback.reportSnapshot(library: library))
                    }.disabled(reportSheet != nil || NSApp?.keyWindow?.sheetParent != nil)
                }
                CommandMenu("Playback") {
                    Button(playback.paused ? "Play" : "Pause") { playback.toggle() }
                        .keyboardShortcut(.space, modifiers: []).disabled(!playback.ready)
                    Button("Back 10 Seconds") { playback.seek(-10) }
                        .keyboardShortcut(.leftArrow, modifiers: []).disabled(playback.ticket == nil)
                    Button("Forward 10 Seconds") { playback.seek(10) }
                        .keyboardShortcut(.rightArrow, modifiers: []).disabled(playback.ticket == nil)
                    Button("Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }
                        .keyboardShortcut("f", modifiers: []).disabled(!playback.ready)
                    Button("Close Player") { playback.stop() }
                        .keyboardShortcut(.escape, modifiers: []).disabled(playback.choice == nil)
                }
            }
        #else
            WindowGroup { screen }
        #endif
    }

    var screen: some View {
        Root().environment(library).environment(playback)
            .task {
                #if os(macOS)
                    lifecycle.playback = playback
                    lifecycle.library = library
                #endif
                playback.history = { [weak library] in library?.history }
                playback.didStop = { [weak library] in
                    guard let history = library?.history else { return }
                    Task {
                        await history.flush()
                        if library?.history === history { await library?.refresh(.jellyfin, resumeOnly: true) }
                    }
                }
                playback.preferences = { [weak library] film in library?.preferences(for: film) }
                playback.didSelectTracks = { [weak library] ticket in library?.remember(ticket) }
                await library.restore()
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

enum Destination: String, CaseIterable, Identifiable {
    case home = "Home"
    case library = "Library"
    case live = "Live TV"
    case search = "Search"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "books.vertical"
        case .live: "tv"
        case .search: "magnifyingglass"
        }
    }
}

struct Root: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var destination: Destination = .home
    struct SourceSheet: Identifiable {
        let id = UUID()
        let source: Source?
    }
    @State private var sheet: SourceSheet?

    var body: some View {
        ZStack {
            navigation
                .disabled(playback.choice != nil)
                .accessibilityHidden(playback.choice != nil)
                .opacity(playback.choice == nil ? 1 : 0)
            if playback.choice != nil {
                NowPlaying {
                    let issue = playback.issue
                    playback.stop()
                    destination = .home
                    if issue == .rejected { manage(.jellyfin) }
                }
            }
        }
        .sheet(item: $sheet) { selected in
            SourcesView(initial: selected.source)
                #if os(macOS)
                    .frame(width: 520, height: 570)
                #endif
        }
        #if os(macOS)
            .onDisappear { if playback.choice != nil { playback.stop() } }
        #endif
    }

    private func manage(_ value: Source? = nil) {
        sheet = SourceSheet(source: value)
    }

    @ViewBuilder private var navigation: some View {
        #if os(macOS)
            NavigationSplitView {
                List(selection: $destination) {
                    Section("Browse") {
                        ForEach(Destination.allCases) { tab in Label(tab.rawValue, systemImage: tab.symbol).tag(tab) }
                    }
                    Section("Sources") {
                        ForEach(Source.allCases) { item in
                            if library.accounts[item] != nil || library.issues[item] != nil {
                                Button {
                                    manage(item)
                                } label: {
                                    StatusRow(source: item)
                                }.buttonStyle(.plain)
                            }
                        }
                        Button {
                            manage()
                        } label: {
                            Label("Manage Sources", systemImage: "plus.circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .navigationSplitViewColumnWidth(min: 185, ideal: 215, max: 270)
            } detail: {
                Browse(destination: destination, manage: manage)
                    .navigationTitle(playback.choice?.title ?? destination.rawValue)
                    .toolbar(playback.choice == nil ? .automatic : .hidden, for: .windowToolbar)
            }
        #else
            TabView(selection: $destination) {
                ForEach(Destination.allCases) { tab in
                    Tab(
                        tab.rawValue, systemImage: tab.symbol, value: tab,
                        role: tab == .search ? .search : nil
                    ) {
                        NavigationStack {
                            Browse(destination: tab, manage: manage)
                                .navigationTitle(tab.rawValue)
                        }
                    }
                }
            }
            #if os(iOS)
                .tabViewStyle(.sidebarAdaptable)
            #endif
        #endif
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
