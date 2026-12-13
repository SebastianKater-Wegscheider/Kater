import Foundation
import MediaCore

@main @MainActor
struct CheckGuide {
    enum Check: Error { case setup, timing, preserved, replaced, removed }
    static func main() async {
        do {
            guard CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]) else {
                throw Check.setup
            }
            let source = try Account(source: .playlist, address: "http://127.0.0.1:\(port)/tv/list.m3u")
            let library = Library(vault: Vault(service: "cloud.kater.player.check-" + UUID().uuidString))
            try await library.connect(source, remember: false)
            guard let first = library.channels.first, first.current(at: .now)?.title == "Before",
                let cached = library.shelves[.playlist]?.guideLastUpdated,
                let due = library.shelves[.playlist]?.guideRefreshAfter
            else { throw Check.setup }
            await library.toggle(first)
            await library.refreshDueGuides(at: due.addingTimeInterval(-1))
            guard library.favourites.first?.url.query == "revision=1" else { throw Check.timing }
            await library.refreshDueGuides(at: due)
            guard library.favourites.first?.url.query == "revision=2",
                library.favourites.first?.current(at: .now)?.title == "Before",
                library.shelves[.playlist]?.guideLastUpdated == cached,
                library.shelves[.playlist]?.guideFailed == true, library.issues[.playlist] == nil
            else { throw Check.preserved }
            print("A failed guide refresh kept the saved listing and favourite with a fresh channel URL")
            await library.refreshDueGuides(at: .distantFuture)
            guard library.favourites.first?.url.query == "revision=2" else { throw Check.timing }
            await library.refresh(.playlist)
            guard library.favourites.first?.url.query == "revision=3",
                library.favourites.first?.current(at: .now)?.title == "Latest",
                library.shelves[.playlist]?.guideFailed == false
            else { throw Check.replaced }
            await library.disconnect(.playlist)
            guard library.channels.isEmpty, library.favourites.isEmpty, library.accounts.isEmpty else {
                throw Check.removed
            }
            print("An explicit retry replaced the saved listing and removing the source cleared it")
        } catch {
            if let error = error as? Check { print("Failed", error) } else { print("Failed", type(of: error)) }
            exit(1)
        }
    }
}
