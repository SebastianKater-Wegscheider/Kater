import Foundation

// Copied only into the disposable check-viewing package. The shipping
// target has no subtitle seeding API, embedded test key or external login.
extension Vault {
    public func seedSubtitle(_ ticket: Ticket) async throws {
        guard let edition = SubtitleEdition(ticket: ticket) else { throw PlaybackIssue.invalidData }
        let hash = try await SubtitleEdition.fingerprint(for: ticket)
        let option = SubtitleOption(id: 93, language: "en", release: "Synthetic caption", exact: true,
            hearingImpaired: false, translated: false, foreignOnly: false, fingerprint: hash, automatic: true)
        let saved = SubtitleDownload(option: option, text: "1\n00:00:01,000 --> 00:00:08,000\nDownloaded cue\n", delay: 300)
        try saveSubtitle(.init(track: saved, removed: false), for: edition)
    }

    @MainActor public static func flushSubtitle(_ session: SubtitleSession) async {
        await session.waitForCompletion()
    }
}
