import Foundation
#if !KATER_IOS15
import Synchronization
#endif

/// One redirect chain per transport stream. Keep every origin in the chain so
/// an intermediate same-origin redirect cannot hide the original sign-in.
public final class LiveRedirects: Sendable {
    private let history: Mutex<[URL]>

    public init(_ url: URL) throws {
        history = Mutex([try HTTP.address(url.absoluteString)])
    }

    public func follow(_ proposed: URLRequest) -> URLRequest? {
        guard let url = proposed.url, (try? HTTP.address(url.absoluteString)) != nil else { return nil }
        return history.withLock { hops in
            guard hops.count <= 5, let previous = hops.last,
                Self.permits(url, after: previous, history: hops) else { return nil }
            hops.append(url)
            // Both inputs are GETs. Construct a fresh request even for a
            // relative Location so no headers, referrer or body are replayed.
            return URLRequest(url: url)
        }
    }

    private static func permits(_ url: URL, after previous: URL, history: [URL]) -> Bool {
        let secure = url.scheme?.lowercased() == "https"
        if !secure && previous.scheme?.lowercased() == "https" { return false }
        let port = url.port ?? (secure ? 443 : 80)
        let foreign = history.filter { hop in
            let wasSecure = hop.scheme?.lowercased() == "https"
            let oldPort = hop.port ?? (wasSecure ? 443 : 80)
            let upgrade = !wasSecure && secure && oldPort == 80 && port == 443
            let sameOrigin = wasSecure == secure && oldPort == port
            return hop.host()?.lowercased() != url.host()?.lowercased() || !(sameOrigin || upgrade)
        }
        if foreign.isEmpty { return true }
        guard secure else { return false }

        // A CDN can issue its own signed query. Never carry the provider's
        // Xtream path credentials or original query secrets across origins.
        let destination = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let loginKeys: Set<String> = ["username", "password", "passwd", "user", "pass", "x-plex-token", "x-emby-token"]
        guard !query.contains(where: { loginKeys.contains($0.name.lowercased()) }) else { return false }
        let sensitive = loginKeys.union(["key", "apikey", "api_key", "token", "access_token", "secret", "auth", "signature", "sig"])
        let segments = url.pathComponents
        func containsSecret(_ value: String) -> Bool {
            if value.utf8.count >= 4 { return destination.contains(value) }
            return segments.contains(value) || query.contains { $0.value == value }
        }
        for hop in foreign {
            let path = hop.pathComponents.filter { $0 != "/" }
            if let index = path.firstIndex(where: { ["live", "movie", "series", "timeshift"].contains($0.lowercased()) }),
                path.count >= index + 4 {
                if containsSecret(path[index + 1]) || containsSecret(path[index + 2]) { return false }
            } else if path.count == 3, destination.contains("/\(path[0])/\(path[1])/") {
                return false
            }
            for item in URLComponents(url: hop, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
                guard sensitive.contains(item.name.lowercased()), let value = item.value, !value.isEmpty else { continue }
                if containsSecret(value) { return false }
            }
        }
        return true
    }
}
