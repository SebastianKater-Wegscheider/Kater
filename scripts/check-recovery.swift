import AVFoundation
import Darwin
import Foundation
import MediaCore

/// Two separate processes use the application's Library, Playback, and a disposable Keychain service.
@MainActor @main
struct CheckRecovery {
    enum Check: Error { case fixture, timeout, unsavedPause, wrongPosition, sourceIsolation, failedReset }
    static func main() async {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, let id = UUID(uuidString: arguments[2]) else { exit(2) }
        let service = "cloud.kater.player.check-" + id.uuidString
        let vault = Vault(service: service)
        let folder = URL.applicationSupportDirectory.appending(component: service)
        let library = Library(vault: vault)
        let playback = Playback()
        playback.history = { _ in library.history }
        playback.player.isMuted = true
        do {
            if arguments[1] == "cleanup" {
                for source in Source.allCases {
                    if source == .jellyfin, let saved = try await vault.restore(source) {
                        try? await Jellyfin(saved.0).logout()
                    }
                    try await vault.remove(source)
                }
                if FileManager.default.fileExists(atPath: folder.path) {
                    try FileManager.default.removeItem(at: folder)
                }
                return
            }
            let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
            let input = try Account(
                source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
            if arguments[1] == "interrupt" {
                try await library.connect(input, remember: true)
                guard let account = library.accounts[.jellyfin],
                    let film = library.films.first(where: { $0.series == nil })
                else {
                    throw Check.fixture
                }
                playback.play(.film(film, account), at: 1120)
                try await wait { playback.ready && playback.position > 1120.15 }
                await library.history?.flush()
                try await Jellyfin(account).logout()
                try await wait { playback.position >= 1122 }
                playback.player.pause()
                try await wait { playback.paused && playback.reportFailed }
                let file = folder.appending(component: account.id.uuidString).appendingPathExtension("progress")
                try await wait { FileManager.default.fileExists(atPath: file.path) }
                guard abs(playback.position - 1122) <= 1 else { throw Check.unsavedPause }
                print("Interrupted after the failed pause at", playback.position)
                fflush(stdout)
                // No stop, finish, termination callback, or cleanup in the playback process.
                _exit(0)
            }
            guard arguments[1] == "restore" else { throw Check.fixture }
            await library.restore()
            try await wait { library.issues[.jellyfin] == .rejected }
            guard library.resumed.isEmpty, library.catalogue.movies.isEmpty, library.catalogue.shows.isEmpty,
                let saved = library.history?.positions.first, abs(saved.local - 1122) <= 1,
                let local = library.libraries[saved.accountID]?.films.first(where: { $0.itemID == saved.item }),
                library.history?.needsRetry == true
            else { throw Check.unsavedPause }
            print("A new process restored the pending stop", saved.local, "and hid the revoked library")
            let playlist = try Account(source: .playlist, address: "http://127.0.0.1:18791/channels.m3u")
            try await library.connect(playlist, remember: false)
            guard let channel = library.channels.first(where: { !$0.requiresRelay }) else { throw Check.fixture }
            playback.play(.channel(channel, playlist))
            try await wait { playback.ready && playback.player.timeControlStatus == .playing }
            guard library.issues[.jellyfin] == .rejected else { throw Check.sourceIsolation }
            let report = playback.reportSnapshot(library: library).text
            guard report.contains("Live stream"), report.contains("Progress pending"),
                ![
                    password, "Fixture", channel.name, channel.url.absoluteString, "127.0.0.1", local.name, "http://",
                    "https://",
                ].contains(where: report.contains)
            else { throw Check.sourceIsolation }
            print("Live playback report excluded fixture titles, credentials and addresses")
            await playback.finish()
            print("HLS played while Jellyfin was signed out")
            try await library.renew(password: password)
            try await wait { library.history?.positions.isEmpty == true && !library.loading.contains(.jellyfin) }
            guard let account = library.accounts[.jellyfin],
                let resumed = library.resumed.first(where: { $0.itemID == local.itemID }),
                abs(resumed.position - saved.local) < 2
            else { throw Check.wrongPosition }
            playback.play(.film(resumed, account), startPaused: true)
            try await wait { playback.ready && playback.paused }
            let current = playback.player.currentTime().seconds
            guard abs(current - saved.local) <= 2 else { throw Check.wrongPosition }
            print("Reauthenticated, synced and sought to", current, "in AVPlayer")
            await playback.finish()
            playback.play(.film(resumed, account), at: 0, startPaused: true)
            try await wait { playback.ready }
            await playback.finish()
            await library.refresh(.jellyfin)
            guard !library.resumed.contains(where: { $0.itemID == local.itemID }) else { throw Check.failedReset }
            await library.disconnect(.jellyfin)
            await library.disconnect(.playlist)
            print("Movie reset and temporary sources removed")
        } catch {
            if let issue = error as? PlaybackIssue {
                print("Failed", issue.localizedDescription)
            } else if let check = error as? Check {
                print("Failed", check)
            } else {
                print("Failed", type(of: error))
            }
            exit(1)
        }
    }

    static func wait(_ done: () -> Bool) async throws {
        let start = ContinuousClock.now
        while !done() {
            if start.duration(to: .now) > .seconds(15) { throw Check.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
