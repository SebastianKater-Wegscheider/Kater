import CloudKit
import MediaCore
import SwiftUI

extension Library {
    var destinations: [Destination] {
        let legacy = Destination.allCases.filter { $0 != .watch && $0 != .listen && $0 != .discover }
        guard hasMusic else { return legacy }
        if usesMusicTabs {
            let video = !servers.isEmpty
            let live = accounts[.playlist] != nil || accounts[.xtream] != nil
            let mixed = video || live || hasListening
            var tabs: [Destination] = [.home, .library]
            if live { tabs.append(.live) }
            if mixed { tabs.append(.listen) }
            return tabs + [.search]
        }
        if accounts.isEmpty {
            return [.home, .discover, .library, .search]
        }
        return [.home, .watch, .listen, .discover, .search]
    }

    /// Store stable destination names in the active profile’s browse preferences.
    /// Neither tab order nor a translated title is a durable identifier.
    var startTabs: [Destination] {
        destinations.filter { tab in
            #if os(tvOS)
                if tab == .settings { return false }
            #endif
            if tab == .live { return accounts[.playlist] != nil || accounts[.xtream] != nil }
            return true
        }
    }

    var defaultTab: Destination {
        #if !os(tvOS)
            // Preserve the single-purpose audiobook shortcut until the viewer chooses a tab.
            if hasListening && accounts.isEmpty && !hasMusic { return .library }
        #endif
        return .home
    }

    var initialTab: Destination {
        let choice = defaults.string(forKey: Destination.openOnKey) ?? ""
        if choice.isEmpty { return defaultTab }
        let raw = choice == Destination.lastUsed ? defaults.string(forKey: Destination.previousKey) : choice
        return startTabs.first { $0.rawValue == raw } ?? .home
    }

    /// Keep a phone's destinations stable through rotation and temporary outages.
    var usesMusicTabs: Bool {
        #if os(iOS)
            hasMusic && UIDevice.current.userInterfaceIdiom == .phone
        #else
            false
        #endif
    }
}

enum Destination: String, CaseIterable, Identifiable {
    static let openOnKey = "browse.openOn"
    static let previousKey = "browse.previousTab"
    static let lastUsed = "lastUsed"

    case home = "Home"
    case library = "Library"
    case live = "Live TV"
    case search = "Search"
    case watch = "Watch"
    case listen = "Listen"
    case discover = "Discover"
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
                // Profiles with the traditional layout retain their navigation bar search.
                nil
            #endif
        }
    #endif
    var symbol: String {
        switch self {
        case .watch: "tv"
        case .listen: "headphones"
        case .discover: "sparkles"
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
        private(set) var libraryRequest = UUID()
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
                        DetachedPlayer().modifier(LanguageContext()).environment(self).environment(library).environment(playback))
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
        var signInRequest: UUID?

        func open(_ destination: Destination, folder: String = "") {
            // A sidebar shortcut opens the grid. The grid's own picker keeps its filters and stack.
            if destination == .library && self.folder != folder {
                libraryRequest = UUID()
                self.folder = folder
            }
            self.destination = destination
            if destination == .search { searchRequest = UUID() }
        }
    }

    /// Rebuild the selected stack from its own path without keeping inactive
    /// readers alive. Root recreates this window content on a profile switch.
    private struct MacBrowser: View {
        @Environment(MacNavigation.self) private var mac
        @Environment(Library.self) private var library
        @State private var paths: [Destination: NavigationPath] = [:]
        @State private var filters = BrowseFilters()
        @State private var guide = GuideSelection()
        let title: String
        let manage: (Source?) -> Void
        let renew: (UUID) -> Void

        var body: some View {
            let tab = mac.destination
            let path = Binding(get: { paths[tab] ?? NavigationPath() }, set: {
                // SwiftUI clears the previous stack as its view leaves the split view.
                guard mac.destination == tab else { return }
                paths[tab] = $0
            })
            NavigationStack(path: path) {
                Browse(filters: tab == .search ? filters : BrowseFilters(),
                       selection: tab == .live ? guide : GuideSelection(),
                       destination: tab, manage: manage, renew: renew, searchRequest: mac.searchRequest)
                    .navigationTitle(title)
                    .librarySaves(tab == .library)
                    .navigationDestination(for: Destination.self) { target in
                        Browse(selection: target == .live ? guide : GuideSelection(),
                               destination: target, manage: manage, renew: renew)
                            .navigationTitle(LocalizedStringKey(target.rawValue))
                    }
            }
            .id(tab)
            .onChange(of: mac.libraryRequest) {
                paths[.library] = nil
            }
            .onChange(of: Set(library.connections.keys)) { previous, current in
                if !previous.isSubset(of: current) {
                    paths.removeAll()
                    guide = GuideSelection()
                    mac.folder = ""
                }
            }
            .onChange(of: Set(library.music.accounts.connections.map(\.scope))) { previous, current in
                if !previous.isSubset(of: current) { paths.removeAll() }
            }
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

#if os(iOS)
    /// SwiftUI attaches the system search field to TabView. Never share
    /// the text entered in a library with a separate catalogue session.
    @MainActor @Observable
    final class PhoneSearch {
        var presentation = UUID()
        var local = ""
        var catalogue = ""
        var external = false {
            didSet {
                if external != oldValue { catalogue = "" }
            }
        }

        var text: String {
            get { external ? catalogue : local }
            set {
                if external { catalogue = newValue } else { local = newValue }
            }
        }

        func showCatalogue() {
            external = true
            catalogue = ""
            presentation = UUID()
        }

        func submit(_ accounts: MusicAccounts) {
            #if KATER_TEST || (DEBUG && targetEnvironment(simulator))
                guard external, let model = accounts.discovery, model.ready else { return }
                model.query = catalogue
                model.search()
            #endif
        }
    }
#endif

struct Root: View {
    @Environment(\.scenePhase) private var cloudPhase
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var windowWidth
        @State private var phoneSearch = PhoneSearch()
    #endif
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
        var renewal: UUID?
        let opensSettings: Bool
    }
    @State private var sheet: SourceSheet?
    @State private var incoming: CatalogueLink?
    @State private var pendingLink: CatalogueLink?
    #if os(tvOS)
        @State private var revealSidebar = false
        @FocusState private var navigationFocused: Bool
        @State private var pendingShelf: HomeShelf.Link?

        private func sourcePresentation(fullScreen: Bool) -> Binding<SourceSheet?> {
            func matches(_ item: SourceSheet) -> Bool {
                // The short sheet can strand focus above a disabled Connect row
                // when adding another playlist or Xtream account.
                let liveSource = item.source == .playlist || item.source == .xtream
                return (item.renewal != nil || (item.firstSetup && item.source != nil) || liveSource) == fullScreen
            }
            return Binding(
                get: { sheet.flatMap { matches($0) ? $0 : nil } },
                set: { value in
                    if let sheet, matches(sheet) { self.sheet = value }
                })
        }

        private func openShelf(_ link: HomeShelf.Link) {
            guard playback.choice == nil, !library.selectingProfile, !library.switching, sheet == nil,
                !library.showFiles, incoming == nil else { return }
            guard let film = TVTopShelf.resolve(link, in: library), let account = library.account(for: film) else {
                library.actionError = "This title is no longer available on the Home Screen."
                return
            }
            if link.play {
                playback.play(.film(film, account))
            } else {
                incoming = CatalogueLink(action: .open, connection: account.id, item: film.itemID)
            }
        }
    #endif
    @State private var dropped: URL?
    @AppStorage("setup.hasConnectedSource") private var hasConnectedSource = false
    private var firstSetup: Bool {
        library.restored && !hasConnectedSource && library.accounts.isEmpty && library.issues.isEmpty && !library.hasListening && !library.hasMusic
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

    var body: some View {
        ZStack {
            if library.selectingProfile {
                NavigationStack { HouseholdView() }
            } else {
                content.id(library.profile.id)
            }
            KaterLaunch(ready: library.restored || library.selectingProfile)
        }
        .task(id: library.restored && !library.switching && !library.profile.protected && cloudPhase == .active) {
            if cloudPhase == .active, !library.switching { await library.cloud.run(library, playback: playback) }
        }
        #if os(iOS)
        // The tab view is replaced during profile selection. Reset its
        // parent-owned queries here even if the new profile has no music.
        .onChange(of: library.profile.id) {
            phoneSearch = PhoneSearch()
        }
        .onChange(of: library.hasMusic) {
            if !library.hasMusic { phoneSearch = PhoneSearch() }
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
            library.cloud.pause(library, accountChanged: true)
        }
    }

    private var selectedTab: Destination {
        #if os(macOS)
            mac.destination
        #else
            destination
        #endif
    }

    private func select(_ tab: Destination) {
        #if os(macOS)
            mac.open(tab)
        #else
            destination = tab
        #endif
    }

    private var content: some View {
        ZStack {
            Group {
                if firstSetup {
                    FirstSetup(manage: manage)
                } else if library.restored {
                    navigation
                }
            }
                .disabled(inline)
                .accessibilityHidden(inline)
                .opacity(!inline || opening ? 1 : 0)
            InlinePlayer(inline: inline, opening: opening) { connection in
                playback.stop()
                if let connection {
                    renew(connection)
                    return
                }
                #if os(macOS)
                    mac.open(.home)
                #elseif os(iOS)
                    destination = .home
                #endif
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: entered)
        .onChange(of: Set(library.visibleServers.map(\.id))) { _, _ in
            for film in playback.queue.items where library.account(for: film) == nil { playback.queue.remove(film.id) }
        }
        .onChange(of: library.accounts.isEmpty, initial: true) { _, empty in
            if !empty { hasConnectedSource = true }
        }
        .onChange(of: library.restored, initial: true) { _, restored in
            guard restored else { return }
            #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--live-tab") { return }
            #endif
            select(library.initialTab)
        }
        .onChange(of: library.startTabs, initial: true) { previous, available in
            if library.hasMusic { hasConnectedSource = true }
            guard library.restored else { return }
            if !library.destinations.contains(selectedTab) || (previous.contains(selectedTab) && !available.contains(selectedTab)) {
                select(.home)
            }
        }
        .onChange(of: selectedTab) { _, tab in
            guard library.restored, !library.switching, !library.selectingProfile,
                  library.startTabs.contains(tab) else { return }
            library.defaults.set(tab.rawValue, forKey: Destination.previousKey)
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
        .onChange(of: library.restored && library.hasListening, initial: true) { _, enabled in
            guard enabled else { return }
            hasConnectedSource = true
            if library.defaultTab == .library && library.defaults.string(forKey: Destination.openOnKey) == nil {
                select(.library)
            }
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
            #if os(tvOS)
                if let shelf = HomeShelf.Link(url) {
                    if library.restored { openShelf(shelf) }
                    else if !library.selectingProfile && !library.switching { pendingShelf = shelf }
                    return
                }
            #endif
            guard let link = CatalogueLink(url), !library.selectingProfile, !library.switching, playback.choice == nil,
                sheet == nil, !library.showFiles, incoming == nil else { return }
            if library.restored { incoming = link } else { pendingLink = link }
        }
        .onChange(of: library.restored) { _, restored in
            if restored && !library.selectingProfile { incoming = pendingLink }
            pendingLink = nil
            #if os(tvOS)
                if restored, let pendingShelf { openShelf(pendingShelf) }
                pendingShelf = nil
            #endif
        }
        .onChange(of: library.selectingProfile) { _, locked in
            #if os(tvOS)
                if locked { pendingShelf = nil }
            #endif
            if locked { pendingLink = nil; incoming = nil; sheet = nil }
        }
        #if os(tvOS)
            .fullScreenCover(item: $incoming) { link in
                LinkedTitle(link: link)
                    .preferredColorScheme(.dark)
                    .background(Color.black.ignoresSafeArea())
            }
        #else
            .sheet(item: $incoming) { link in
                LinkedTitle(link: link)
                #if os(macOS)
                    .frame(minWidth: 630, minHeight: 520)
                #endif
            }
        #endif
        #if os(tvOS)
            .fullScreenCover(isPresented: Binding(get: { library.settingUpCloud }, set: { library.settingUpCloud = $0 })) {
                NavigationStack {
                    CloudSettings(setup: firstSetup)
                }
                .preferredColorScheme(.dark)
                .background(Color.black.ignoresSafeArea())
            }
        #else
            .sheet(isPresented: Binding(get: { library.settingUpCloud }, set: { library.settingUpCloud = $0 })) {
                NavigationStack {
                    CloudSettings(setup: firstSetup)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { library.settingUpCloud = false }
                            }
                        }
                }
                #if os(macOS)
                    .frame(minWidth: 520, minHeight: 560)
                #endif
            }
        #endif
        .onChange(of: library.cloudWatch) { _, _ in
            library.settingUpCloud = false
            sheet = nil
            #if os(macOS)
                mac.open(.home)
            #else
                destination = .home
            #endif
        }
        #if os(tvOS)
            .fullScreenCover(item: sourcePresentation(fullScreen: true)) { selected in
                SourcesView(initial: selected.source, firstSetup: selected.firstSetup, renewal: selected.renewal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.ignoresSafeArea())
                    .preferredColorScheme(.dark)
            }
        #endif
        .sheet(item: sourceSheet) { selected in
            SourcesView(initial: selected.source, firstSetup: selected.firstSetup,
                renewal: selected.renewal, opensSettings: selected.opensSettings)
                #if !os(iOS)
                    .preferredColorScheme(selected.firstSetup ? .dark : nil)
                #endif
                #if os(macOS)
                    .environment(\.locale, locale)
                    .frame(width: 520, height: 570)
                #endif
        }
        #if os(macOS)
            .background { if inline { PlaybackToolbar() } }
            .onChange(of: mac.signInRequest) { _, connection in
                guard let connection else { return }
                mac.signInRequest = nil
                renew(connection)
            }
            .onChange(of: sheet != nil) { _, open in mac.managing = open }
            .onDisappear {
                mac.managing = false
                if inline { playback.stop() }
            }
        #endif
    }

    private var sourceSheet: Binding<SourceSheet?> {
        #if os(tvOS)
            sourcePresentation(fullScreen: false)
        #else
            $sheet
        #endif
    }

    private func manage(_ value: Source? = nil) {
        // Preserve the entry point even if the last connection changes while the sheet is open.
        #if os(iOS)
            let settings = value == nil && library.accounts.isEmpty && library.issues.isEmpty && !library.hasListening
        #else
            let settings = false
        #endif
        sheet = SourceSheet(source: value, firstSetup: firstSetup, opensSettings: settings)
    }

    private func renew(_ id: UUID) {
        guard let account = library.connections[id], account.source.isMediaServer else { return }
        sheet = SourceSheet(source: account.source, firstSetup: false, renewal: id, opensSettings: false)
    }

    #if os(macOS)
        private func libraryShortcut(_ item: MediaCollection, symbol: String) -> some View {
            let active = mac.destination == .library && mac.folder == item.id
            return Button {
                mac.open(.library, folder: item.id)
            } label: {
                Label(item.name, systemImage: active ? symbol + ".fill" : symbol)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
        }
    #endif

    @ViewBuilder private var navigation: some View {
        #if os(macOS)
            @Bindable var mac = mac
            NavigationSplitView {
                List(selection: $mac.destination) {
                    Section("Browse") {
                        ForEach(library.destinations) { tab in Label(LocalizedStringKey(tab.rawValue), systemImage: tab.symbol).tag(tab) }
                    }
                    if !library.folders.isEmpty && !library.hasMusic {
                        Section("Libraries", isExpanded: $librariesOpen) {
                            ForEach(library.folders) { libraryShortcut($0, symbol: "folder") }
                        }
                    }
                    if !library.boxSets.isEmpty && !library.hasMusic {
                        Section("Collections", isExpanded: $setsOpen) {
                            ForEach(library.boxSets) { libraryShortcut($0, symbol: "square.stack") }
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
                        if library.hasListening {
                            ListeningSourceButton(identifier: "sidebar.listeningSource").buttonStyle(.plain)
                        }
                        Button {
                            manage()
                        } label: {
                            Label("Manage Sources", systemImage: "plus.circle")
                        }
                        .buttonStyle(.plain)
                        if library.cloud.enabled {
                            Button { library.settingUpCloud = true } label: {
                                Label("iCloud", systemImage: "icloud")
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .navigationSplitViewColumnWidth(min: 185, ideal: 215, max: 270)
            } detail: {
                MacBrowser(title: inline ? playback.choice?.title ?? "Kater" : locale.label(mac.destination.rawValue),
                           manage: manage, renew: renew)
            }
            .modifier(ListeningAccessory(audio: library.listening))
        #else
            if library.accounts.isEmpty && library.issues.isEmpty && !library.hasListening && !library.hasMusic {
                // All tabs would otherwise present identical setup screens. Give
                // the source choices the full area, including on compact phones.
                Browse(destination: .home, manage: manage, renew: renew)
            } else {
                #if os(tvOS)
                    // The system TabView takes sidebar focus as soon as it
                    // appears. Mount it on the first Back from the Home root.
                    if destination == .home && !revealSidebar {
                        NavigationStack {
                            Browse(destination: .home, manage: manage, renew: renew)
                                .safeAreaInset(edge: .bottom) {
                                    // Back requires a focus target even before the first
                                    // favourite or when an empty source cannot refresh.
                                    if library.films.isEmpty, library.favourites.isEmpty,
                                        !library.hasListening, !library.hasMusic, playback.queue.items.isEmpty {
                                        VStack(spacing: 28) {
                                            if library.channels.isEmpty, library.failures.isEmpty, library.busy.isEmpty {
                                                Text("No films or episodes yet")
                                            }
                                            Button { revealSidebar = true } label: {
                                                Label("Navigation", systemImage: "sidebar.left")
                                            }
                                            .focused($navigationFocused)
                                            .onAppear { navigationFocused = true }
                                            .accessibilityIdentifier("home.navigation")
                                        }
                                        .padding(.bottom, 60)
                                    }
                                }
                                .onExitCommand { revealSidebar = true }
                        }
                        .preferredColorScheme(.dark)
                        .modifier(ListeningAccessory(audio: library.listening))
                    } else {
                        tabs
                    }
                #else
                    tabs
                #endif
            }
        #endif
    }

    #if !os(macOS)
        private var sections: some View {
            TabView(selection: $destination) {
                ForEach(library.destinations.filter { !library.usesMusicTabs || $0 != .search }) { tab in
                    let music = library.usesMusicTabs && tab == .listen
                    let title: LocalizedStringKey = music ? "Music" : LocalizedStringKey(tab.rawValue)
                    Tab(title, systemImage: music ? "music.note" : tab.symbol, value: tab, role: tab.role) {
                        NavigationStack {
                            Browse(destination: tab, manage: manage, renew: renew)
                                .librarySaves(tab == .library)
                                #if !os(tvOS)
                                    .navigationTitle(title)
                                #endif
                        }
                        #if os(iOS)
                            .environment(\.horizontalSizeClass, windowWidth)
                            .padding(.top, windowWidth == .regular && tab != .search ? 14 : 0)
                        #endif
                    }
                }
                #if os(iOS)
                    if library.usesMusicTabs {
                        Tab("Search", systemImage: "magnifyingglass", value: Destination.search, role: .search) {
                            @Bindable var search = phoneSearch
                            NavigationStack {
                                Browse(phoneSearch: phoneSearch, destination: .search, manage: manage, renew: renew)
                                    .navigationTitle("Discover")
                            }
                            .id(search.presentation)
                            .searchable(text: $search.text, prompt: search.external ? "Search the catalogue" : "Search")
                            .onSubmit(of: .search) {
                                if destination == .search { search.submit(library.music.accounts) }
                            }
                        }
                    }
                #endif
            }
        }

        @ViewBuilder private var tabs: some View {
            #if os(iOS)
                if library.usesMusicTabs {
                    @Bindable var search = phoneSearch
                    sections
                        .tabViewSearchActivation(.searchTabSelection)
                        .environment(search)
                        .onChange(of: search.presentation) { destination = .search }
                        .onChange(of: search.catalogue) {
                            if search.catalogue.isEmpty { search.submit(library.music.accounts) }
                        }
                        .onChange(of: library.music.accounts.selectedID) { search.external = false }
                        .modifier(ListeningAccessory(audio: library.listening))
                } else {
                    regularTabs
                }
            #else
                regularTabs
            #endif
        }

        private var regularTabs: some View {
            sections
            .tabViewStyle(.sidebarAdaptable)
            #if os(iOS)
                // Only the tab strip uses the bottom placement. Each stack keeps its real window width.
                .environment(\.horizontalSizeClass, library.hasMusic ? windowWidth : .compact)
                .modifier(ListeningAccessory(audio: library.listening))
            #elseif os(tvOS)
                .preferredColorScheme(.dark)
                .modifier(ListeningAccessory(audio: library.listening))
                .modifier(TVSidebar())
                .modifier(TVGuideLayer())
            #endif
        }
    #endif
}

#if os(iOS)
/// The first decision is where to look. Show individual providers on demand.
private struct MobileFirstSetup: View {
    @Environment(Library.self) private var library
    @Environment(\.verticalSizeClass) private var height
    @State private var addingMusic: MusicService?
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var addingAudiobookshelf = false
    let manage: (Source?) -> Void

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        NavigationStack {
            Group {
                if pad { padLayout } else { phoneLayout }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profiles & Settings", systemImage: "gearshape") { manage(nil) }
                        .accessibilityIdentifier("welcome.settings")
                }
            }
        }
        .sheet(item: $addingMusic) { service in
            NavigationStack {
                MusicEditor(service: service, account: nil) { addingMusic = nil }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { addingMusic = nil } }
                    }
            }
        }
        .sheet(isPresented: $addingAudiobookshelf) {
            NavigationStack {
                ListeningConnection(audio: library.listening, standalone: true) {
                    addingAudiobookshelf = false
                }
            }
        }
    }

    private var padLayout: some View {
        GeometryReader { space in
            let size = space.size
            if size.width >= 880 && size.width > size.height {
                let width = size.width * 0.48
                HStack(spacing: 0) {
                    brandPanel(width: width, height: size.height)
                    ScrollView {
                        sourcePicker.frame(minHeight: size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                let banner = max(220, min(size.width * 0.58, size.height * 0.38))
                ScrollView {
                    VStack(spacing: 0) {
                        brandPanel(width: size.width, height: banner)
                        sourcePicker.frame(minHeight: max(0, size.height - banner))
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .ignoresSafeArea(.container, edges: .vertical)
    }

    private func brandPanel(width: CGFloat, height: CGFloat) -> some View {
        let side = min(216, width * 0.48, height * 0.56)
        return Image("KaterMark")
            .resizable().scaledToFit()
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .accessibilityLabel("Kater")
            .accessibilityIdentifier("welcome.mark")
            .frame(width: width, height: height)
            .background(.black)
    }

    private var sourcePicker: some View {
        VStack(spacing: 24) {
            Text("Choose your first source.")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("welcome.introduction")
            choices
            CloudSetupButton().tint(.primary)
            PrivacyButton(title: "Privacy", labelTint: .primary)
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 24)
        .padding(.vertical, 56)
        .frame(maxWidth: .infinity)
    }

    private var phoneLayout: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 16)
                    if height != .compact {
                        Image("KaterMark")
                            .resizable().scaledToFit()
                            .frame(width: 122, height: 122)
                            .frame(height: 84)
                            .padding(.bottom, 14)
                            .accessibilityHidden(true)
                    }
                    Text("Kater")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Choose your first source.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .accessibilityIdentifier("welcome.introduction")
                    choices.padding(.top, height == .compact ? 20 : 36)
                    CloudSetupButton().padding(.top, 16)
                    Spacer(minLength: 24)
                    PrivacyButton(title: "Privacy")
                        .font(.footnote)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 12)
                }
                .frame(maxWidth: 480, minHeight: space.size.height)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        }
    }

    private var choices: some View {
        VStack(spacing: 0) {
            Menu {
                Button("Jellyfin") { manage(.jellyfin) }.accessibilityIdentifier("welcome.Jellyfin")
                Button("Emby") { manage(.emby) }.accessibilityIdentifier("welcome.Emby")
                Button("Plex") { manage(.plex) }.accessibilityIdentifier("welcome.Plex")
                Button("Audiobookshelf") { addingAudiobookshelf = true }
                    .accessibilityIdentifier("listening.source")
            } label: {
                row("Media Server", detail: "Jellyfin, Emby, Plex and more", symbol: "server.rack")
            }
            .accessibilityIdentifier("welcome.media")
            Divider().padding(.leading, pad ? 64 : 56)
            Menu {
                ForEach(MusicService.allCases) { service in
                    Button { addingMusic = service } label: { Text(verbatim: service.title) }
                }
            } label: {
                row("Music", detail: "DroppedNeedle or Navidrome", symbol: "music.note")
            }
            .accessibilityIdentifier("welcome.music")
            Divider().padding(.leading, pad ? 64 : 56)
            Menu {
                Button("M3U playlist") { manage(.playlist) }
                Button("Xtream Codes") { manage(.xtream) }
            } label: {
                row("Live TV", detail: "M3U playlist or Xtream Codes", symbol: "tv")
            }
            .accessibilityIdentifier("welcome.live")
            Divider().padding(.leading, pad ? 64 : 56)
            Button { library.showFiles = true } label: {
                row("Files & Folders", detail: pad ? "On this iPad or on the network" : "On this iPhone or on the network",
                    symbol: "folder", menu: false)
            }
            .accessibilityIdentifier("welcome.files")
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var padDetail: Color {
        .primary.opacity(contrast == .increased ? 1 : 0.65)
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String, menu: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(pad ? .title2 : .title3)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: pad ? 34 : 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(pad ? .title3.weight(.semibold) : .headline)
                Text(detail).font(pad ? .callout : .subheadline)
                    .foregroundStyle(pad ? AnyShapeStyle(padDetail) : AnyShapeStyle(.secondary))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: menu ? "chevron.up.chevron.down" : "chevron.forward")
                .font(.footnote.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(pad ? AnyShapeStyle(padDetail) : AnyShapeStyle(.tertiary))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(minHeight: pad ? 86 : 74)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
#endif

/// Appears only after restoration has ruled out a saved account or a Keychain issue.
private struct FirstSetup: View {
    @Environment(Library.self) private var library
    let manage: (Source?) -> Void
    #if os(macOS)
        private let width: CGFloat = 320
    #endif

    var body: some View {
        #if os(tvOS)
            TVWelcome(manage: manage, firstSetup: true)
                .preferredColorScheme(.dark)
                .background(Color.black.ignoresSafeArea())
        #elseif os(iOS)
            MobileFirstSetup(manage: manage)
        #else
            standardSetup
        #endif
    }

    #if os(macOS)
    private var standardSetup: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 32)
                    Text("One library for films, series, live TV, music and audiobooks.")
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
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(minHeight: 48)
                                .foregroundStyle(.black)
                                .background(.white, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .accessibilityIdentifier("welcome.Jellyfin")
                        .buttonStyle(.plain)
                        Button("Connect Emby") { manage(.emby) }
                            .accessibilityIdentifier("welcome.Emby")
                        Button("Connect Plex") { manage(.plex) }
                            .accessibilityIdentifier("welcome.Plex")
                        ListeningSourceButton()
                        MusicSourceButton()
                        Menu {
                            Button("M3U playlist") { manage(.playlist) }
                            Button("Xtream Codes") { manage(.xtream) }
                        } label: {
                            Text("Set Up Live TV").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityIdentifier("welcome.live")
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.82))
                        Button { library.showFiles = true } label: {
                            Label("Files & Folders", systemImage: "folder").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.plain)
                        CloudSetupButton()
                        if library.profiles.count > 1 {
                            Button("Profiles & Settings") { manage(nil) }
                        }
                        PrivacyButton()
                            .font(.footnote)
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.75))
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
    #endif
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
                    NowPlaying { connection in
                        playback.stop()
                        if let connection { mac.signInRequest = connection }
                        else { mac.open(.home) }
                    }
                    if playback.issue == nil && !playback.ready && playback.choice?.isLive != true {
                        OpeningIndicator()
                    }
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

struct InlinePlayer: View {
    let inline: Bool
    let opening: Bool
    let recover: (UUID?) -> Void
    @Environment(Playback.self) private var playback

    var body: some View {
        let presenting = inline && playback.nextEpisode == nil
        let visible = presenting && !opening
        if inline, let next = playback.nextEpisode {
            NextEpisodeView(film: next).id(next.id)
        }
        // Back returns control to the library immediately. Keep AVKit mounted
        // and inert while tvOS completes an in-flight display change.
        if presenting || playback.retainsVideoSurface {
            NowPlaying(opening: !visible, recover: recover)
                .opacity(visible ? 1 : 0)
                .disabled(!presenting)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
        }
        if presenting && opening { OpeningIndicator() }
    }
}

private struct OpeningIndicator: View {
    @Environment(Playback.self) private var playback
    @State private var visible = false
    #if os(tvOS)
        @FocusState private var waiting: Bool
        @FocusState private var cancelFocused: Bool
    #endif

    var body: some View {
        ZStack {
            #if os(tvOS)
                // Keep the waiting target mounted while Cancel takes focus.
                // Removing it can lose a Back press that spans the transition.
                Color.clear.contentShape(Rectangle())
                    .focusable(!cancelFocused)
                    .focusEffectDisabled()
                    .focused($waiting)
                    .onAppear { waiting = true }
                    .accessibilityHidden(true)
            #endif
            if visible {
                HStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    Text(playback.reconnecting ? "Reconnecting…" : "Opening…").font(.callout.weight(.medium))
                    #if os(tvOS)
                        Button("Cancel") { playback.stop() }
                            .playbackButtonStyle()
                            .buttonBorderShape(.capsule)
                            .fixedSize()
                            .focused($cancelFocused)
                            .onAppear { cancelFocused = true }
                            .accessibilityIdentifier("playback.cancel")
                    #else
                        Button {
                            playback.stop()
                        } label: {
                            Label("Cancel", systemImage: "xmark").labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("playback.cancel")
                    #endif
                }
                    #if os(tvOS)
                        .fixedSize()
                        .padding(.leading, 28).padding(.trailing, 16).padding(.vertical, 16)
                    #else
                        .padding(.leading, 22).padding(.trailing, 4).padding(.vertical, 5)
                    #endif
                    .openingIndicatorBackground()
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
            #if os(tvOS)
                .onExitCommand { dismiss() }
            #else
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            #endif
        }
        .onChange(of: playback.choice != nil) { _, started in if started { dismiss() } }
    }
}
