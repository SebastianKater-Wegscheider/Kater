import Foundation
import Testing

@testable import MediaCore

@Test func transportRedirectsUseFreshRequestsAndBoundEveryHop() throws {
    let source = try #require(URL(string: "https://tv.example/live/viewer/p%40ss/1.ts?token=private123"))
    let chain = try LiveRedirects(source)
    var request = URLRequest(url: URL(string: "https://TV.example:443/next")!)
    for key in ["Authorization", "X-Emby-Token", "Cookie", "X-Plex-Token", "Referer"] {
        request.setValue("private", forHTTPHeaderField: key)
    }
    request.httpBody = Data("private".utf8)
    let fresh = try #require(chain.follow(request))
    #expect(fresh.allHTTPHeaderFields?.isEmpty != false && fresh.httpBody == nil)
    #expect(fresh.url?.query == nil)
    for url in [
        "file:///a", "https://u:p@cdn.example/x", "http://tv.example/x", "https://cdn.example/?key=private123",
        "https://cdn.example/live/viewer/p%40ss/1.ts", "https://tv.example:444/?password=private",
        "https://cdn.example/?token=private123"
    ] {
        #expect(chain.follow(URLRequest(url: URL(string: url)!)) == nil)
    }
    let cdn = URLRequest(url: URL(string: "https://cdn.example/signed?signature=independent")!)
    #expect(chain.follow(cdn)?.url == cdn.url)
    let later = URLRequest(url: URL(string: "https://cdn.example/next?sig=private123")!)
    #expect(chain.follow(later) == nil)
    for _ in 0..<3 { #expect(chain.follow(cdn) != nil) }
    #expect(chain.follow(cdn) == nil)
    #expect(throws: PlaybackIssue.invalidAddress) { try LiveRedirects(URL(string: "http://name:pw@example.org/")!) }
    let upgrade = try LiveRedirects(URL(string: "http://origin.example/1")!)
    #expect(upgrade.follow(URLRequest(url: URL(string: "https://origin.example/2")!)) != nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func liveRedirectLoopbackRelay() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    for (path, expected) in [("hop", PlaybackIssue.busy), ("foreign", .offline), ("again", .offline)] {
        let relay = LiveRelay()
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/\(path)"))
        await #expect(throws: expected) { try await relay.start(url: url) }
        await relay.stop()
    }
}
