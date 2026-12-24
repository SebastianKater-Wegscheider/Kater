import MediaCore
import SwiftUI

@main @MainActor
struct CheckGuide {
    enum Check: Error { case setup, timing, preserved, replaced, removed, selection, scroll, filter, timeout }
    static func main() async {
        let service = "cloud.kater.player.check-" + UUID().uuidString
        let vault = Vault(service: service)
        let folder = URL.applicationSupportDirectory.appending(component: service)
        do {
            guard CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]) else {
                throw Check.setup
            }
            let source = try Account(source: .playlist, address: "http://127.0.0.1:\(port)/tv/list.m3u")
            let library = Library(vault: vault)
            try await library.connect(source, remember: true)
            guard let first = library.channels.first, first.current(at: .now)?.title == "Before",
                let cached = library.shelves[.playlist]?.guideLastUpdated,
                let due = library.shelves[.playlist]?.guideRefreshAfter
            else { throw Check.setup }
            let listing = folder.appending(component: source.id.uuidString)
            let original = try Data(contentsOf: listing)
            library.updateLive { state in
                state.pinned = library.stations.liveGroups.map(\.id)
                state.positions[""] = first.id
                state.visited(first.id)
            }
            await library.endTemporarySessions()
            let saved = try await vault.livePreferences()
            guard saved == library.live else { throw Check.preserved }
            await library.toggle(first)
            let restored = try await vault.restore(.playlist)
            guard restored?.1.favourites == [first.id], try Data(contentsOf: listing) == original else {
                throw Check.preserved
            }
            print("Favourites survived restore without rewriting the guide")
            await library.refreshDueGuides(at: due.addingTimeInterval(-1))
            guard library.shelves[.playlist]?.guideRefreshAfter == due,
                library.shelves[.playlist]?.guideFailed == false else { throw Check.timing }
            await library.refreshDueGuides(at: due)
            guard library.favourites.first?.url == first.url,
                library.favourites.first?.current(at: .now)?.title == "Before",
                library.shelves[.playlist]?.guideLastUpdated == cached,
                library.shelves[.playlist]?.guideFailed == true, library.issues[.playlist] == nil,
                let retry = library.shelves[.playlist]?.guideRefreshAfter, retry > .now
            else { throw Check.preserved }
            await library.refreshDueGuides(at: retry.addingTimeInterval(-1))
            guard library.shelves[.playlist]?.guideFailed == true else { throw Check.timing }
            await library.refreshDueGuides(at: retry)
            guard library.favourites.first?.url == first.url,
                library.favourites.first?.current(at: .now)?.title == "Recovered",
                library.shelves[.playlist]?.guideFailed == false,
                let recovered = library.shelves[.playlist]?.guideLastUpdated, recovered > cached
            else { throw Check.replaced }
            print("A scheduled guide retry restored listings without reloading the playlist")
            await library.refresh(.playlist)
            guard library.favourites.first?.url.query == "revision=2",
                library.favourites.first?.current(at: .now)?.title == "Recovered",
                library.shelves[.playlist]?.guideLastUpdated == recovered,
                library.shelves[.playlist]?.guideFailed == true, library.issues[.playlist] == nil
            else { throw Check.preserved }
            print("A full refresh with invalid guide data kept listings and updated the stream URL")
            await library.refresh(.playlist)
            guard library.favourites.first?.url.query == "revision=3",
                library.favourites.first?.current(at: .now)?.title == "Latest",
                library.shelves[.playlist]?.guideFailed == false
            else { throw Check.replaced }
            guard try await vault.livePreferences() == saved else { throw Check.preserved }
            await library.disconnect(.playlist)
            guard try await vault.livePreferences() == LivePreferences(), try await vault.restore(.playlist) == nil,
                !FileManager.default.fileExists(atPath: listing.appendingPathExtension("stars").path),
                library.channels.isEmpty, library.favourites.isEmpty, library.accounts.isEmpty
            else {
                throw Check.removed
            }
            print("An explicit retry replaced the saved listing and removing the source cleared it")
            try await navigation(library: library, port: port)
            try? FileManager.default.removeItem(at: folder)
        } catch {
            try? await vault.remove(.playlist)
            try? FileManager.default.removeItem(at: folder)
            if let error = error as? Check { print("Failed", error) } else { print("Failed", type(of: error)) }
            exit(1)
        }
    }

    /// Host the real guide in an off-screen window. The fixture returns 404 for
    /// media. Navigation and failure recovery must work without a video feed.
    static func navigation(library: Library, port: UInt16) async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        await library.restore()
        let input = try Account(source: .playlist, address: "http://127.0.0.1:\(port)/stations.m3u")
        try await library.connect(input, remember: false)
        let channels = library.channels
        guard channels.count == 10000 else { throw Check.setup }
        let player = Playback()
        player.player.isMuted = true
        let selection = GuideSelection()
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 680, height: 470),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(
            rootView: Browse(selection: selection, destination: .live, manage: { _ in })
                .environment(library).environment(player).environment(MacNavigation())
                .frame(width: 680, height: 470))
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.close()
        }
        func scroll(_ view: NSView) -> NSScrollView? {
            if let result = view as? NSScrollView { return result }
            for sub in view.subviews { if let result = scroll(sub) { return result } }
            return nil
        }
        func wait(_ condition: () -> Bool, line: Int = #line) async throws {
            let start = ContinuousClock.now
            repeat {
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                try await Task.sleep(for: .milliseconds(50))
                if start.duration(to: .now) > .seconds(5) {
                    print(
                        "Wait timed out at line", line, "position", scroll(host)?.documentVisibleRect.maxY ?? 0,
                        "total", scroll(host)?.documentView?.bounds.height ?? 0)
                    throw Check.timeout
                }
            } while !condition()
        }
        func step(_ from: Int, forward: Bool, to: Int) async throws {
            selection.tune(
                channels[from - 1], within: selection.channels(in: library), library: library, playback: player)
            try await wait { player.issue == .missing }
            player.step(forward: forward, in: library)
            try await wait { player.issue == .missing }
            guard player.selectedChannelID == channels[to - 1].id else { throw Check.selection }
            await player.finish()
            try await wait { selection.lastChannel == channels[to - 1].id }
        }
        try await wait { (scroll(host)?.documentView?.bounds.height ?? 0) > 4000 }
        guard let guide = scroll(host) else { throw Check.scroll }
        try await step(1, forward: false, to: 10000)
        try await wait { guide.documentVisibleRect.maxY >= (guide.documentView?.bounds.height ?? .infinity) - 60 }
        try await step(10000, forward: true, to: 1)
        try await wait { guide.documentVisibleRect.minY < 400 }
        print("Guide scrolled to station 10000 and back to 1 after closing the player")
        await library.toggle(channels[19])
        await library.toggle(channels[78])
        library.updateLive { $0.scope = LivePreferences.favourites }
        try await wait { (guide.documentView?.bounds.height ?? .infinity) < 1000 }
        try await step(20, forward: true, to: 79)
        guard let group = library.stations.liveGroups.first(where: { $0.raw == "Group 1" }) else { throw Check.filter }
        library.updateLive { $0.scope = group.id }
        guard selection.channels(in: library).count == 5000 else { throw Check.filter }
        print("Stepping within favourites and switching to a provider group passed")
        await library.disconnect(.playlist)
    }
}
