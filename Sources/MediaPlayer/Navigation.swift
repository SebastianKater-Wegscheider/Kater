import MediaCore
import SwiftUI

enum Destination: String, CaseIterable, Identifiable {
    case home = "Home"
    case library = "Library"
    case live = "Live TV"
    case search = "Search"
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
        }
    }
}

#if os(macOS)
    @Observable @MainActor
    final class MacNavigation {
        var destination: Destination = .home
        var searchRequest = UUID()
        var managing = false

        func open(_ destination: Destination) {
            self.destination = destination
            if destination == .search { searchRequest = UUID() }
        }
    }
#endif

struct Root: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    #if os(macOS)
        @Environment(MacNavigation.self) private var mac
    #else
        @State private var destination: Destination = .home
    #endif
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
                    #if os(macOS)
                        mac.open(.home)
                    #else
                        destination = .home
                    #endif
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
            .onChange(of: sheet != nil) { _, open in mac.managing = open }
            .onDisappear {
                mac.managing = false
                if playback.choice != nil { playback.stop() }
            }
        #endif
    }

    private func manage(_ value: Source? = nil) {
        sheet = SourceSheet(source: value)
    }

    @ViewBuilder private var navigation: some View {
        #if os(macOS)
            @Bindable var mac = mac
            NavigationSplitView {
                List(selection: $mac.destination) {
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
                Browse(destination: mac.destination, manage: manage, searchRequest: mac.searchRequest)
                    .navigationTitle(playback.choice?.title ?? mac.destination.rawValue)
                    .toolbar(playback.choice == nil ? .automatic : .hidden, for: .windowToolbar)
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
                            tab.rawValue, systemImage: tab.symbol, value: tab,
                            role: tab.role
                        ) {
                            NavigationStack {
                                Browse(destination: tab, manage: manage)
                                    #if !os(tvOS)
                                        .navigationTitle(tab.rawValue)
                                    #endif
                            }
                        }
                    }
                }
                #if os(iOS)
                    .tabViewStyle(.sidebarAdaptable)
                #endif
            }
        #endif
    }
}
