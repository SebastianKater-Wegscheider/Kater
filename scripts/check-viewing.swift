import AVKit
import MediaCore
import SwiftUI

@main @MainActor
struct CheckViewing {
    struct Failure: Error { let message: String }

    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        let playback = Playback()
        playback.player.isMuted = true
        // Root shows the browser only after restoration and first setup.
        // Match the app's startup with an isolated returning viewer.
        let service = "cloud.kater.viewing." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: service) else {
            throw Failure(message: "Could not isolate viewing preferences")
        }
        defer { defaults.removePersistentDomain(forName: service) }
        defaults.set(true, forKey: "setup.hasConnectedSource")
        let library = Library(vault: Vault(service: service), defaults: defaults)
        await library.restore()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 600),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = PlayerWindowLevel.Anchor()
        window.contentView = host
        host.floating = true
        guard window.level == .floating else { throw Failure(message: "Player did not float") }
        host.restore()
        guard window.level == .normal else { throw Failure(message: "Window remained above other apps") }
        var keys = ""
        let mapping = Binding(get: { keys }, set: { keys = $0 })
        MacAction.play.binding(mapping).wrappedValue = "z"
        MacAction.back.binding(mapping).wrappedValue = "z"
        guard MacAction.play.key(keys) == "z", MacAction.back.key(keys) == .leftArrow else {
            throw Failure(message: "Shortcut collision")
        }
        MacAction.play.binding(mapping).wrappedValue = "-"
        guard MacAction.play.key(keys) == .space else { throw Failure(message: "Shortcut reset") }
        print("Verified alternate shortcuts, collision handling and restoring the previous window level")
        // Mount the split view and player together to exercise the actual window toolbar.
        window.contentView = NSHostingView(rootView: Root()
            .defaultAppStorage(defaults)
            .environment(playback).environment(library).environment(MacNavigation())
            .environment(\.scenePhase, .active)
            .frame(width: 900, height: 600))
        window.orderBack(nil)
        do {
            try await exercise(playback, window: window)
            await playback.finish()
            window.close()
        } catch {
            print("Viewing check failed", error)
            await playback.finish()
            window.close()
            defaults.removePersistentDomain(forName: service)
            exit(1)
        }
    }

    static func exercise(_ playback: Playback, window: NSWindow) async throws {
        guard let port = UInt16(CommandLine.arguments[1]) else { throw Failure(message: "Invalid port") }
        let account = try Account(source: .jellyfin, address: "http://127.0.0.1:\(port)", secret: "fixture", userID: "test")
        let journal = ProgressJournal(account: account, vault: nil)
        playback.history = { _ in journal }
        func episode(_ id: String) throws -> Film {
            let item: [String: Any] = [
                "id": account.id.uuidString + "/" + id, "itemID": id, "title": "Test", "seriesID": "series",
                "series": "Viewing", "episode": id, "seasonNumber": 1, "episodeNumber": 1, "overview": "", "position": 0, "duration": 12,
            ]
            return try JSONDecoder().decode(Film.self, from: JSONSerialization.data(withJSONObject: item))
        }

        func wait(_ name: String, _ seconds: Int = 6, until ready: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(seconds)
            while !ready() {
                if let issue = playback.issue { throw issue }
                guard ContinuousClock.now < deadline else {
                    throw Failure(message: "Timed out waiting for \(name) at \(playback.position)")
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            print("Passed", name)
            fflush(stdout)
        }

        let first = try episode("first"), next = try episode("next"), queued = try episode("queued")
        #if !KATER_AV_ONLY
            let tracker = TraktPlaybackProbe()
            let trackingService = "cloud.kater.viewing.trakt." + UUID().uuidString
            let tracked = try await tracker.session(Vault(service: trackingService))
            playback.traktLookup = { film in
                guard film.id == first.id, let title = TraktTitle(film: film, providers: ["tmdb":"17"]) else { return nil }
                return (tracked, title)
            }
        #endif
        playback.following = { $0.id == first.id ? next : nil }
        playback.queue.add(queued)
        playback.queue.add(next)
        try await wait("browser toolbar visible before playback") { window.toolbar?.isVisible == true }
        playback.play(.film(first, account))
        try await wait("first episode", 18) { playback.ready }
        try await wait("browser toolbar hidden during playback") { window.toolbar?.isVisible == false }
        guard (playback.mpv != nil) == (CommandLine.arguments[2] == "mkv") else {
            throw Failure(message: "Unexpected playback engine")
        }
        try await wait("automatic recap skip", 3) { playback.position >= 3.95 }
        try await wait("queued title before series order", 4) { playback.creditsNext?.id == queued.id }
        try await wait("credits countdown", 3) { playback.run.remaining == 4 }
        try await wait("advance during credits", 8) { playback.ticket?.item.id == queued.id && playback.ready }
        guard window.toolbar?.isVisible == false else { throw Failure(message: "Toolbar returned during autoplay") }
        #if !KATER_AV_ONLY
            playback.traktLookup = nil
            try await tracker.verify(tracked)
            try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(component: trackingService))
            print("Passed Trakt completion exactly once during automatic credit advance")
        #endif
        try await wait("short outro", 3) { playback.creditsNext?.id == next.id }
        try await wait("first tick of short outro", 3) { playback.run.remaining == 4 }
        try await wait("end card", 5) { playback.nextEpisode?.id == next.id }
        guard (1...4).contains(playback.run.remaining ?? 9) else { throw Failure(message: "Countdown reset") }
        try await wait("continued countdown", 7) { playback.ticket?.item.id == next.id && playback.ready }
        guard playback.run.items == 3 && playback.confirmNext else { throw Failure(message: "Missing check-in") }
        try await wait("automatic chapter skip", 4) { playback.position >= 7.4 }
        playback.queue.add(first)
        try await wait("check-in end card", 8) { playback.nextEpisode?.id == first.id }
        try await Task.sleep(for: .seconds(6))
        guard playback.nextEpisode?.id == first.id && playback.run.remaining == nil else {
            throw Failure(message: "Unattended playback continued")
        }
        playback.advance()
        try await wait("manual confirmation", 8) { playback.ticket?.item.id == first.id && playback.ready }
        playback.queue.add(next)
        playback.setSleepTimer(minutes: 15)
        guard playback.sleepDeadline != nil else { throw Failure(message: "Timer not armed") }
        playback.setSleepTimer(atEnd: true)
        guard playback.sleepDeadline == nil && playback.stopAfterItem else { throw Failure(message: "Timer not replaced") }
        playback.seek(to: 10)
        try await wait("sleep before queued item") { playback.choice == nil }
        try await wait("browser toolbar restored after playback") { window.toolbar?.isVisible == true }
        guard playback.queue.items == [next] && !playback.sleepAtEnd else { throw Failure(message: "Queue or timer lost") }

        playback.queue.clear()
        var choices = Shelf()
        playback.savedSpeed = { choices.speed(for: $0) }
        playback.didChangeSpeed = { choices.setSpeed($1, for: $0) }
        playback.savedAudioDelay = { choices.audioDelay(for: $0) }
        playback.didChangeAudioDelay = { choices.setAudioDelay($1, for: $0) }
        playback.savedDelay = { choices.subtitleDelay(for: $0) }
        playback.didChangeDelay = { choices.setSubtitleDelay($1, for: $0) }
        let timing = try episode("timing")
        let hybrid = CommandLine.arguments[2] == "mkv"
        playback.play(.film(timing, account), captions: hybrid ? 2 : -1, startPaused: true)
        try await wait("timing file", 10) { playback.ready && playback.paused }
        playback.setSpeed(1.25)
        if hybrid {
            for mode in [SoundPreset.dialogue, .night, .original] {
                playback.setSound(mode)
                try await Task.sleep(for: .milliseconds(150))
                guard playback.ready && playback.issue == nil && playback.sound == mode else {
                    throw Failure(message: "Sound preset interrupted playback")
                }
            }
            playback.setAudioDelay(200)
            playback.setSubtitleDelay(-500)
            playback.seek(to: 4)
            try await wait("independent timing after seek") {
                abs(playback.currentTime - 4) < 0.6 && playback.audioDelayMS == 200 && playback.subtitleDelayMS == -500
            }
            playback.changeTracks(audio: 1, captions: -1)
            try await wait("subtitles off") { playback.ticket?.captionIndex == -1 && playback.audioDelayMS == 200 }
            playback.changeTracks(audio: 1, captions: 2)
            try await wait("subtitle timing restored") { playback.ticket?.captionIndex == 2 && playback.subtitleDelayMS == -500 }
        }
        #if !KATER_AV_ONLY
            guard let original = playback.ticket else { throw Failure(message: "Missing subtitle fixture ticket") }
            let service = "cloud.kater.viewing.subtitle." + UUID().uuidString
            let vault = Vault(service: service)
            try await vault.seedSubtitle(original)
            playback.subtitleStorage = { _ in (vault, true) }
        #endif
        await playback.finish()
        playback.play(.film(timing, account), captions: hybrid ? 2 : -1, startPaused: true)
        try await wait("series speed and file timing after reopening", 10) {
            playback.ready && playback.speed == 1.25 && (!hybrid || (playback.audioDelayMS == 200 && playback.subtitleDelayMS == -500))
        }
        #if !KATER_AV_ONLY
            do {
                try await wait("version-specific saved subtitle", 10) { playback.subtitles?.saved != nil }
                guard let session = playback.subtitles else { throw Failure(message: "Missing subtitle session") }
                if hybrid {
                    guard !playback.usingDownloadedSubtitles else { throw Failure(message: "Embedded track replaced") }
                    session.enableSaved()
                }
                playback.seek(to: 4)
                try await wait("saved cue displayed after seek") {
                    playback.displayedCaption == "Downloaded cue" && playback.subtitleDelayMS == 300
                }
                playback.setSubtitleDelay(650)
                guard playback.subtitleDelayMS == 650 else { throw Failure(message: "Independent subtitle delay") }
                session.useBuiltIn()
                try await wait("return to original track and timing") {
                    !playback.usingDownloadedSubtitles && playback.subtitleDelayMS == (hybrid ? -500 : 0)
                        && playback.ticket?.captionIndex == (hybrid ? 2 : -1)
                }
                session.enableSaved()
                try await wait("downloaded subtitle offset retained") {
                    playback.displayedCaption == "Downloaded cue" && playback.subtitleDelayMS == 650
                }
                session.remove()
                await Vault.flushSubtitle(session)
                guard !playback.usingDownloadedSubtitles && session.saved == nil && session.removed
                else { throw Failure(message: "Caption removal") }
            } catch {
                await vault.removeSubtitles(owner: account.id)
                throw error
            }
            await vault.removeSubtitles(owner: account.id)
            try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(component: service))
        #endif
        await playback.finish()
    }
}
