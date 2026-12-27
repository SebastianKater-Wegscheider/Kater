import Foundation
import Testing

@testable import MediaCore

@Test func homeShelfOnlySharesOneUnlockedProfileWithConsent() {
    #expect(HomeShelf.eligible(enabled: true, profiles: 1, protected: false, locked: false))
    #expect(!HomeShelf.eligible(enabled: false, profiles: 1, protected: false, locked: false))
    #expect(!HomeShelf.eligible(enabled: true, profiles: 0, protected: false, locked: false))
    #expect(!HomeShelf.eligible(enabled: true, profiles: 2, protected: false, locked: false))
    #expect(!HomeShelf.eligible(enabled: true, profiles: 1, protected: true, locked: false))
    #expect(!HomeShelf.eligible(enabled: true, profiles: 1, protected: false, locked: true))
}

@Test func shelfActionsAcceptOnlyExactOpaqueLinks() {
    let token = UUID()
    for play in [true, false] {
        let link = HomeShelf.Link(token: token, play: play)
        #expect(HomeShelf.Link(link.url) == link)
        #if KATER_TEST
            #expect(link.url.scheme == "kater-test")
            let other = "kater"
        #else
            #expect(link.url.scheme == "kater")
            let other = "kater-test"
        #endif
        #expect(HomeShelf.Link(URL(string: other + "://shelf" + link.url.path)!) == nil)
        #expect(HomeShelf.Link(link.url.appending(queryItems: [URLQueryItem(name: "url", value: "bad")])) == nil)
        #expect(HomeShelf.Link(link.url.appendingPathComponent("extra")) == nil)
    }
    for bad in ["https://shelf/play/", "kater://shelf/remove/", "kater://other/play/", "kater://shelf/play/../"] {
        #expect(HomeShelf.Link(URL(string: bad + token.uuidString)!) == nil)
    }
}

@Test func homeShelfFailsClosedOnStaleMissingOrDamagedCache() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(HomeShelf.read(from: directory, now: now) == nil)
    try HomeShelf(sections: [.init(title: "Empty", items: [])], now: now).write(to: directory)
    #expect(HomeShelf.read(from: directory, now: now) == nil)
    let items = [0.0, 10, 100, -1, .nan, .infinity, 40].map {
        HomeShelf.Item(token: UUID(), title: "North Lake", position: $0, duration: 40, artwork: UUID())
    }
    let section = HomeShelf.Section(title: "Continue Watching", items: items)
    #expect(section.items.map(\.progress) == [0, 0.25, 1, 0, 0, 0])
    let snapshot = HomeShelf(sections: [section], now: now)
    try snapshot.write(to: directory)
    #expect(HomeShelf.read(from: directory, now: now) == snapshot)
    #expect(HomeShelf.read(from: directory, now: now.addingTimeInterval(86400)) == nil)
    try Data("broken".utf8).write(to: directory.appendingPathComponent("shelf.json"))
    #expect(HomeShelf.read(from: directory, now: now) == nil)
}
