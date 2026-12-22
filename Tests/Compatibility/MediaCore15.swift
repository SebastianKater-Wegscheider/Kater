// SPDX-License-Identifier: MPL-2.0
import Foundation

// Run on a modern Mac with the same compile conditions as the portable core.
// The device compile is a separate step, with availability checking enabled.
@main
struct MediaCore15 {
    static func main() async throws {
        let start = ContinuousClock.now
        var seek = PlaybackSeek()
        let old = seek.begin(at: 22, now: start)
        let latest = seek.begin(at: 8, now: start)
        precondition(!seek.complete(old, actual: 22, now: start))
        precondition(!seek.expired(at: start + .milliseconds(7999)))
        precondition(seek.expired(at: start + .seconds(8)))
        precondition(seek.complete(latest, actual: 8, now: start))
        precondition(!seek.expired(at: start + .milliseconds(1199)))
        precondition(seek.expired(at: start + .milliseconds(1200)))
        precondition(Duration.seconds(Int.max) + .seconds(1) == .milliseconds(Int.max))
        precondition(Duration.seconds(Int.min) + .seconds(-1) == .milliseconds(Int.min))
        let fraction = Duration.seconds(1.25).components
        precondition(fraction.seconds == 1 && fraction.attoseconds == 250_000_000_000_000_000)
        let sleeper = Task { try await Task.sleep(for: Duration.seconds(30)) }
        sleeper.cancel()
        do { try await sleeper.value; fatalError("Cancelled timer completed") } catch is CancellationError {}

        let counter = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: 2000) { _ in counter.withLock { $0 += 1 } }
        precondition(counter.withLock { $0 } == 2000)
        let root = URL(string: "https://example.invalid/path%20one?q=a%2Bb")!
        let user = root.appending(component: "a/b?c#d%")
        precondition(user.absoluteString == "https://example.invalid/path%20one/a%2Fb%3Fc%23d%25?q=a%2Bb")
        precondition(root.appending(path: "api/items").path(percentEncoded: true) == "/path%20one/api/items")
        precondition(root.query(percentEncoded: true) == "q=a%2Bb")
        precondition(root.host() == "example.invalid")
        precondition(URL.cachesDirectory.lastPathComponent == "Caches")
        precondition(URL.applicationSupportDirectory.lastPathComponent == "Application Support")
        precondition(Track.languageCode("de-AT") == "deu" && Track.languageCode("en_US") == "eng")
        precondition(Track.languageCode("ger") == "deu" && Track.languageCode("und") == nil)
        for link in ["https://example.invalid/a%G.mkv", "https://example.invalid/a b.mkv", "https://example.invalid/a%00.mkv"] {
            precondition((try? MediaLink(data: Data(link.utf8), kind: .strm)) == nil)
        }
        let redirects = try LiveRedirects(URL(string: "https://example.invalid/live/a/b/1")!)
        precondition(redirects.follow(URLRequest(url: URL(string: "http://example.invalid/stream")!)) == nil)
        print("iOS 15 core compatibility checks passed")
    }
}
