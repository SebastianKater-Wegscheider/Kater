import MediaCore
import SwiftUI

enum Destination: String, CaseIterable, Identifiable {
    case home = "Home"
    case library = "Library"
    case live = "Live TV"
    case search = "Search"
    #if os(tvOS)
        case watchlist = "Watchlist"
        case settings = "Settings"
    #endif
    var id: String { rawValue }
    #if !os(macOS)
        var role: TabRole? {
            #if os(tvOS)
                self == .search ? .search : nil
            #else
                // Keep the search field in the navigation bar even in compact layouts.
                nil
            #endif
        }
    #endif
    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "books.vertical"
        case .live: "tv"
        case .search: "magnifyingglass"
        #if os(tvOS)
            case .watchlist: "bookmark"
            case .settings: "gearshape"
        #endif
        }
    }
}

#if os(macOS)
    @Observable @MainActor
    final class MacNavigation: NSObject, NSWindowDelegate {
        var folder = ""
        var detached = false
        var mini = false
        var videoKey = false
        @ObservationIgnored private(set) var videoWindow: NSWindow?
        @ObservationIgnored private weak var session: Playback?
        @ObservationIgnored private var regularFrame: NSRect?

        func present(_ playback: Playback, library: Library, compact: Bool, activate: Bool = true) {
            guard playback.choice != nil else { return }
            if videoWindow == nil {
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 900, height: 560),
                    styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.identifier = NSUserInterfaceItemIdentifier("player.video")
                window.minSize = NSSize(width: 350, height: 218)
                window.title = "Now Playing"
                window.backgroundColor = .black
                window.delegate = self
                session = playback
                videoWindow = window
                detached = true
                window.contentView = NSHostingView(
                    rootView:
                        DetachedPlayer().environment(self).environment(library).environment(playback))
                window.center()
            }
            guard let window = videoWindow else { return }
            if !window.styleMask.contains(.fullScreen) {
                if compact && !mini {
                    regularFrame = window.frame
                    var rect = window.frame
                    rect.origin.y = rect.maxY - 250
                    rect.size = NSSize(width: 400, height: 250)
                    window.setFrame(window.constrainFrameRect(rect, to: window.screen), display: true)
                } else if !compact && mini, let regularFrame {
                    window.setFrame(regularFrame, display: true)
                }
                mini = compact
                window.level = compact || UserDefaults.standard.bool(forKey: "mac.above") ? .floating : .normal
                window.collectionBehavior = compact ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.fullScreenPrimary]
            }
            if activate {
                window.makeKeyAndOrderFront(nil)
            } else {
                window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
                window.orderBack(nil)
            }
        }

        func dock() {
            detached = false
            videoWindow?.close()
        }

        func windowDidBecomeKey(_ notification: Notification) { videoKey = true }
        func windowDidResignKey(_ notification: Notification) { videoKey = false }
        func windowWillClose(_ notification: Notification) {
            let stop = detached
            videoWindow?.contentView = nil
            videoWindow = nil
            detached = false
            mini = false
            videoKey = false
            if stop && session?.choice != nil { session?.stop() }
            session = nil
        }

        var destination: Destination = .home
        var searchRequest = UUID()
        var managing = false

        func open(_ destination: Destination, folder: String = "") {
            self.folder = folder
            self.destination = destination
            if destination == .search { searchRequest = UUID() }
        }
    }

    // The split view's sidebar toggle and back button live in the window toolbar,
    // outside the content that fades out behind the player.
    private struct PlaybackToolbar: NSViewRepresentable {
        final class Anchor: NSView {
            private weak var toolbar: NSToolbar?
            private var wasVisible = false
            private var visibility: NSKeyValueObservation?

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                restore()
                guard let toolbar = window?.toolbar else { return }
                self.toolbar = toolbar
                wasVisible = toolbar.isVisible
                // SwiftUI can show the toolbar again when the playing title changes.
                visibility = toolbar.observe(\.isVisible, options: .new) { [weak self] _, change in
                    guard change.newValue == true else { return }
                    Task { @MainActor in
                        guard let toolbar = self?.toolbar, toolbar.isVisible else { return }
                        toolbar.isVisible = false
                    }
                }
                toolbar.isVisible = false
            }

            func restore() {
                visibility = nil
                toolbar?.isVisible = wasVisible
                toolbar = nil
            }
        }

        func makeNSView(context: Context) -> Anchor { Anchor() }
        func updateNSView(_ view: Anchor, context: Context) {}
        static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.restore() }
    }
#endif

struct Root: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    #if os(macOS)
        @Environment(MacNavigation.self) private var mac
        @State private var librariesOpen = true
        @State private var setsOpen = false
    #else
        #if DEBUG && targetEnvironment(simulator)
            @State private var destination: Destination =
                ProcessInfo.processInfo.arguments.contains("--live-tab") ? .live : .home
        #else
            @State private var destination: Destination = .home
        #endif
    #endif
    struct SourceSheet: Identifiable {
        let id = UUID()
        let source: Source?
        let firstSetup: Bool
    }
    @State private var sheet: SourceSheet?
    @State private var incoming: CatalogueLink?
    @State private var pendingLink: CatalogueLink?
    @State private var dropped: URL?
    @AppStorage("setup.hasConnectedSource") private var hasConnectedSource = false
    private var firstSetup: Bool {
        library.restored && !hasConnectedSource && library.accounts.isEmpty && library.issues.isEmpty
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    private var inline: Bool {
        #if os(macOS)
            playback.choice != nil && !mac.detached
        #else
            playback.choice != nil
        #endif
    }

    private var opening: Bool {
        playback.choice != nil && playback.issue == nil && !entered
    }

    @ViewBuilder var body: some View {
        if library.selectingProfile {
            NavigationStack { HouseholdView() }
        } else {
            content.id(library.profile.id)
        }
    }

    private var content: some View {
        ZStack {
            Group {
                if firstSetup {
                    FirstSetup(manage: manage)
                } else {
                    navigation
                }
            }
                .disabled(inline)
                .accessibilityHidden(inline)
                .opacity(!inline || opening ? 1 : 0)
            if inline, let next = playback.nextEpisode {
                NextEpisodeView(film: next).id(next.id)
            } else if inline {
                NowPlaying(opening: opening) {
                    let issue = playback.issue
                    playback.stop()
                    #if os(macOS)
                        mac.open(.home)
                    #elseif os(iOS)
                        destination = .home
                    #endif
                    if issue == .rejected { manage(.jellyfin) }
                }
                .opacity(opening ? 0 : 1)
                .allowsHitTesting(!opening)
                .accessibilityHidden(opening)
                if opening { OpeningIndicator() }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: entered)
        .onChange(of: Set(library.visibleServers.map(\.id))) { _, _ in
            for film in playback.queue.items where library.account(for: film) == nil { playback.queue.remove(film.id) }
        }
        .onChange(of: library.accounts.isEmpty, initial: true) { _, empty in
            if !empty { hasConnectedSource = true }
        }
        .onChange(of: playback.choice != nil) { _, active in
            if !active { entered = false }
        }
        .task(id: playback.ready) {
            guard playback.ready, !entered else { return }
            #if os(iOS)
                // Present on the first picture. Audio-only streams and external playback
                // still need controls even when there will never be a local frame.
                if playback.firstPicture != playback.startedAt && !playback.player.isExternalPlaybackActive {
                    try? await Task.sleep(for: .milliseconds(850))
                }
            #endif
            if !Task.isCancelled && playback.ready { entered = true }
        }
        #if os(iOS)
            .onChange(of: playback.firstPicture) { _, start in
                if playback.ready && start == playback.startedAt { entered = true }
            }
        #endif
        .alert(
            "Kater",
            isPresented: Binding(
                get: { library.actionError != nil },
                set: {
                    if !$0 { library.actionError = nil }
                })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(library.actionError ?? ""))
        }
        .sheet(isPresented: Binding(get: { library.showFiles }, set: { library.showFiles = $0 }),
                onDismiss: { dropped = nil }) { FilesBrowser(dropped: dropped) }
            #if os(macOS)
                .dropDestination(for: URL.self) { urls, _ in
                    guard playback.choice == nil, let file = urls.first, file.isFileURL else { return false }
                    dropped = file
                    library.showFiles = true
                    return true
                }
            #endif
        .onOpenURL { url in
            guard let link = CatalogueLink(url), !library.selectingProfile, !library.switching, playback.choice == nil,
                sheet == nil, !library.showFiles, incoming == nil else { return }
            if library.restored { incoming = link } else { pendingLink = link }
        }
        .onChange(of: library.restored) { _, restored in
            if restored && !library.selectingProfile { incoming = pendingLink }
            pendingLink = nil
        }
        .onChange(of: library.selectingProfile) { _, locked in
            if locked { pendingLink = nil; incoming = nil; sheet = nil }
        }
        .sheet(item: $incoming) { link in
            LinkedTitle(link: link)
            #if os(macOS)
                .frame(minWidth: 630, minHeight: 520)
            #endif
        }
        .sheet(item: $sheet) { selected in
            SourcesView(initial: selected.source, firstSetup: selected.firstSetup)
                .preferredColorScheme(selected.firstSetup ? .dark : nil)
                #if os(macOS)
                    .frame(width: 520, height: 570)
                #endif
        }
        #if os(macOS)
            .background { if inline { PlaybackToolbar() } }
            .onChange(of: sheet != nil) { _, open in mac.managing = open }
            .onDisappear {
                mac.managing = false
                if inline { playback.stop() }
            }
        #endif
    }

    private func manage(_ value: Source? = nil) {
        sheet = SourceSheet(source: value, firstSetup: firstSetup)
    }

    @ViewBuilder private var navigation: some View {
        #if os(macOS)
            @Bindable var mac = mac
            NavigationSplitView {
                List(selection: $mac.destination) {
                    Section("Browse") {
                        ForEach(Destination.allCases) { tab in Label(LocalizedStringKey(tab.rawValue), systemImage: tab.symbol).tag(tab) }
                    }
                    if !library.folders.isEmpty {
                        Section("Libraries", isExpanded: $librariesOpen) {
                            ForEach(library.folders) { item in
                                Button {
                                    mac.open(.library, folder: item.id)
                                } label: {
                                    Label(
                                        item.name,
                                        systemImage: mac.folder == item.id && mac.destination == .library
                                            ? "folder.fill" : "folder")
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !library.boxSets.isEmpty {
                        Section("Collections", isExpanded: $setsOpen) {
                            ForEach(library.boxSets) { item in
                                Button {
                                    mac.open(.library, folder: item.id)
                                } label: {
                                    Label(item.name, systemImage: "square.stack")
                                }.buttonStyle(.plain)
                            }
                        }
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
                .onChange(of: mac.destination) { _, value in
                    if value != .library { mac.folder = "" }
                }
                .navigationSplitViewColumnWidth(min: 185, ideal: 215, max: 270)
            } detail: {
                NavigationStack {
                    Browse(
                        initialFolder: mac.folder, destination: mac.destination, manage: manage,
                        searchRequest: mac.searchRequest
                    )
                    .navigationTitle(inline ? playback.choice?.title ?? "Kater" : locale.label(mac.destination.rawValue))
                }.id(mac.destination.rawValue + mac.folder)
            }
        #else
            if !library.restored {
                ProgressView()
            } else if library.accounts.isEmpty && library.issues.isEmpty {
                // All tabs would otherwise present identical setup screens. Give
                // the source choices the full area, including on compact phones.
                Browse(destination: .home, manage: manage)
            } else {
                TabView(selection: $destination) {
                    ForEach(Destination.allCases) { tab in
                        Tab(
                            LocalizedStringKey(tab.rawValue), systemImage: tab.symbol, value: tab,
                            role: tab.role
                        ) {
                            NavigationStack {
                                Browse(destination: tab, manage: manage)
                                    #if !os(tvOS)
                                        .navigationTitle(LocalizedStringKey(tab.rawValue))
                                    #endif
                            }
                        }
                    }
                }
                .tabViewStyle(.sidebarAdaptable)
                #if os(tvOS)
                    .preferredColorScheme(.dark)
                    .modifier(TVSidebar())
                #endif
            }
        #endif
    }
}

/// Appears only after restoration has ruled out a saved account or a Keychain issue.
private struct FirstSetup: View {
    @Environment(Library.self) private var library
    let manage: (Source?) -> Void
    #if os(tvOS)
        private let width: CGFloat = 760
    #else
        private let width: CGFloat = 320
    #endif

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 32)
                    Text("One library for your films, series and live TV.\nStart watching on the go and pick up where you left off at home.")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: width)
                        .accessibilityIdentifier("welcome.introduction")
                    Spacer(minLength: 32)
                    VStack(spacing: 12) {
                        Button {
                            manage(.jellyfin)
                        } label: {
                            Text("Connect Jellyfin")
                                .fontWeight(.medium)
                                .frame(maxWidth: .infinity)
                                #if !os(tvOS)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .frame(minHeight: 48)
                                    .foregroundStyle(.black)
                                    .background(.white, in: Capsule())
                                    .contentShape(Capsule())
                                #endif
                        }
                        .accessibilityIdentifier("welcome.Jellyfin")
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                        #endif
                        Button("Connect Emby") { manage(.emby) }
                        Button("Connect Plex") { manage(.plex) }
                            .accessibilityIdentifier("welcome.Emby")
                        Menu {
                            Button("M3U playlist") { manage(.playlist) }
                            Button("Xtream Codes") { manage(.xtream) }
                        } label: {
                            Text("Set Up Live TV").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityIdentifier("welcome.live")
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.82))
                        #endif
                        #if !os(tvOS)
                            Button { library.showFiles = true } label: {
                                Label("Files & Folders", systemImage: "folder").frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.plain)
                        #endif
                        if library.profiles.count > 1 {
                            Button("Profiles & Settings") { manage(nil) }
                        }
                        PrivacyButton()
                            #if !os(tvOS)
                                .font(.footnote)
                                .buttonStyle(.plain)
                                .foregroundStyle(.white.opacity(0.75))
                            #endif
                    }
                    .frame(maxWidth: width)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

#if os(macOS)
    private struct DetachedPlayer: View {
        @Environment(Playback.self) private var playback
        @Environment(MacNavigation.self) private var mac
        var body: some View {
            ZStack {
                Color.black
                if let next = playback.nextEpisode {
                    NextEpisodeView(film: next).id(next.id)
                } else if playback.choice != nil {
                    NowPlaying {
                        playback.stop()
                        mac.open(.home)
                    }
                    if playback.issue == nil && !playback.ready { OpeningIndicator() }
                }
            }
            .onChange(of: playback.choice != nil) { _, active in
                if !active { mac.dock() }
            }
            .onChange(of: playback.choice?.title, initial: true) { _, title in
                mac.videoWindow?.title = title ?? "Now Playing"
            }
        }
    }
#endif

private struct OpeningIndicator: View {
    @Environment(Playback.self) private var playback
    @State private var visible = false

    var body: some View {
        ZStack {
            if visible {
                HStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    Text(playback.reconnecting ? "Reconnecting…" : "Opening…").font(.callout.weight(.medium))
                    Button {
                        playback.stop()
                    } label: {
                        Label("Cancel", systemImage: "xmark").labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("playback.cancel")
                }.padding(.leading, 22).padding(.trailing, 4).padding(.vertical, 5)
                    .glassEffect(.regular, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 80)
            }
        }.task {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { visible = true }
        }
        #if os(tvOS)
            .onExitCommand { playback.stop() }
        #elseif os(macOS)
            .onExitCommand { playback.stop() }
        #endif
    }
}

private struct LinkedTitle: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    let link: CatalogueLink

    private func start(_ film: Film) {
        guard let account = library.account(for: film), playback.choice == nil,
            library.films.contains(where: { $0.id == film.id }) else { return }
        dismiss()
        playback.play(.film(film, account))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let film = library.films.first(where: { $0.id == link.mediaID }),
                    let account = library.account(for: film), account.id == link.connection,
                    let title = library.catalogue.title(for: film) {
                    if link.action == .open {
                        TitleDetail(title: title, play: start)
                    } else {
                        VStack(spacing: 18) {
                            Text(film.name).font(.title2)
                            Text(film.subtitle)
                            Text(account.label).foregroundStyle(.secondary)
                            switch link.action {
                            case .play:
                                Button("Play") { start(film) }
                            case .save:
                                if library.isSaved(title) { Label("Already Saved", systemImage: "checkmark") }
                                else {
                                    Button("Save to Watchlist") {
                                        Task {
                                            guard !library.isSaved(title) else { return }
                                            do { try await library.toggleSaved(title); dismiss() }
                                            catch { problem = error.localizedDescription }
                                        }
                                    }.disabled(library.saving.contains(title.id))
                                }
                            case .download:
                                #if os(tvOS)
                                    Text("Downloads are available on Mac, iPhone and iPad.")
                                #else
                                    if library.isTemporary(account.id) { Text("Downloads require a saved connection.") }
                                    else if library.account(for: film)?.source == .jellyfin {
                                        DownloadControls(film: film) { dismiss() }
                                    } else { Text("Downloads require a Jellyfin connection.") }
                                #endif
                            case .open: EmptyView()
                            }
                            if let problem { Text(LocalizedStringKey(problem)) }
                        }.padding()
                    }
                } else {
                    ContentUnavailableView("Title unavailable in this profile", systemImage: "film")
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .onChange(of: playback.choice != nil) { _, started in if started { dismiss() } }
    }
}
