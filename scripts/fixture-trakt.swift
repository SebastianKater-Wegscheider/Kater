import Foundation

// Compiled exclusively into the temporary check-viewing package.
public actor TraktPlaybackProbe {
    private var starts = 0
    private var stops = [Double]()

    public init() {}

    @MainActor public func session(_ vault: Vault) async throws -> TraktSession {
        let account = TraktAccount(client: "viewing-fixture", redirect: "urn:ietf:wg:oauth:2.0:oob",
            token: "test-access", refresh: "test-refresh", expires: .distantFuture)
        try await vault.saveTrakt(TraktRecord(account: account, playback: true))
        let session = TraktSession(vault: vault, client: TraktClient(send: { try await self.handle($0) }))
        await session.restore()
        return session
    }

    private func handle(_ request: URLRequest) throws -> TraktClient.Reply {
        let body: String
        switch request.url?.path {
        case "/search/tmdb/17":
            body = #"[{"type":"show","show":{"ids":{"tmdb":17,"trakt":23}}}]"#
        case "/shows/23/seasons/1/episodes/1":
            body = #"{"ids":{"trakt":42},"season":1,"number":1}"#
        case "/scrobble/start", "/scrobble/pause", "/scrobble/stop":
            guard let data = request.httpBody, let row = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let episode = row["episode"] as? [String: Any], let ids = episode["ids"] as? [String: Int],
                  ids["trakt"] == 42, let percent = row["progress"] as? Double,
                  let verb = request.url?.lastPathComponent else { throw TraktIssue.invalid }
            if verb == "start" { starts += 1 }
            if verb == "stop" { stops.append(percent) }
            body = #"{"action":"\#(verb)","episode":{"ids":{"trakt":42}}}"#
        case "/oauth/revoke": return .init(status: 200)
        default: throw TraktIssue.invalid
        }
        return .init(status: 200, data: Data(body.utf8))
    }

    public func verify(_ session: TraktSession) async throws {
        await session.settle()
        let pending = await session.pending
        await session.unlink()
        guard pending == 0, starts > 0, stops == [100.0] else { throw TraktIssue.invalid }
    }
}
