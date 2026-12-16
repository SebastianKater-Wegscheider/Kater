import AVFoundation
import Foundation
import MediaCore
import Security

@main @MainActor
struct CheckConnections {
    enum Failure: Error { case catalogue, crossTalk, guide, stale, playback, timeout }

    static func main() async {
        let service = "cloud.kater.connections." + UUID().uuidString
        let vault = Vault(service: service)
        var failed = false
        do { try await exercise(vault, service) }
        catch { print("Connection test failed:", error); failed = true }
        for id in (try? await vault.connectionIDs()) ?? [] { try? await vault.remove(connection: id) }
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        for root in [URL.applicationSupportDirectory, URL.cachesDirectory] {
            try? FileManager.default.removeItem(at: root.appending(component: service))
        }
        exit(failed ? 1 : 0)
    }

    static func wait(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !ready() {
            if ContinuousClock.now > deadline { throw Failure.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    static func gate(_ account: Account, _ path: String) async throws {
        _ = try await URLSession.shared.data(from: account.address.appending(component: path))
    }

    static func exercise(_ vault: Vault, _ service: String) async throws {
        let original = Library(vault: vault)
        for (port, name) in zip(CommandLine.arguments.dropFirst(), ["A", "B"]) {
            let url = "http://127.0.0.1:" + port
            try await original.connect(Account(source: .jellyfin, address: url, username: "Fixture", secret: "test",
                name: name), remember: true)
            try await original.connect(Account(source: .playlist, address: url + "/list.m3u", guide: url + "/guide.xml",
                name: name), remember: true)
        }
        guard original.ordered.count == 4, original.continueWatching.count == 2,
            let favourite = original.channels.last else { throw Failure.catalogue }
        try await original.rename(original.list(.playlist)[1], to: "B Sports")
        await original.toggle(favourite)
        let library = Library(vault: Vault(service: service))
        await library.restore()
        try await Task.sleep(for: .milliseconds(100))
        try await wait { library.busy.isEmpty }
        let search = try await library.discovery.search("North Lake", scope: .all)
        guard search.titles.count == 2, library.continueWatching.count == 2, library.failures.isEmpty,
            let a = library.list(.jellyfin).first, let b = library.list(.jellyfin).last,
            let first = library.films.first(where: { a.owns($0.id) }),
            let second = library.films.first(where: { b.owns($0.id) }),
            first.imageTag == "poster-A", second.imageTag == "poster-B",
            first.position == 1122, second.position == 370,
            library.artwork(for: first) !== library.artwork(for: second),
            library.history(for: first) !== library.history(for: second) else { throw Failure.crossTalk }
        let scoped = try await library.discovery.search("North Lake", scope: .all, connection: b.id)
        guard scoped.titles.count == 1, scoped.episodes.map(\.id) == [second.id] else { throw Failure.crossTalk }
        library.recordViewing(first)
        guard library.recentlyWatched.map(\.id) == [first.id], library.continueWatching.count == 2,
            library.shelf(for: second)?.viewingDates == nil else { throw Failure.crossTalk }
        let trackA = try await Jellyfin(a).prepare(first)
        let trackB = try await Jellyfin(b).prepare(second)
        guard trackA.audio.first?.Language == "eng", trackB.audio.first?.Language == "fra" else { throw Failure.playback }
        let channels = library.channels
        let programmes = try await library.stations.search("North Lake")
        guard search.episodes.count == 2, programmes.count == 2,
            programmes.allSatisfy({ $0.nameMatch && $0.shows.count == 1 && $0.shows[0].start > .now }) else { throw Failure.guide }
        let matches = try await library.stations.search("Match")
        guard matches.count == 2, channels.count == 2, channels[0].name == channels[1].name,
            channels[0].current(at: .now)?.title == "Match A", channels[1].current(at: .now)?.title == "Match B",
            library.favourites.map(\.id) == [channels[1].id],
            let liveA = library.account(for: channels[0]), let liveB = library.account(for: channels[1]),
            liveB.name == "B Sports" else { throw Failure.guide }
        print("Home, search, posters, languages, favourites and both schedules survived restart")
        let address = "http://127.0.0.1:" + CommandLine.arguments[4] + "/base"
        try await library.connect(Account(source: .emby, address: address, username: "Viewer", secret: "fixture",
            name: "Emby C"), remember: true)
        guard let emby = library.list(.emby).first, library.servers.count == 3,
            try await vault.restore(.emby)?.0.id == emby.id,
            let pilot = library.films.first(where: { emby.owns($0.id) }), pilot.position == 62,
            library.history(for: pilot) !== library.history(for: first) else { throw Failure.catalogue }
        let third = Playback()
        third.player.isMuted = true
        third.history = { library.history(for: $0) }
        third.play(.film(pilot, emby))
        try await wait { third.ready || third.issue != nil }
        if let issue = third.issue { throw issue }
        try await wait { third.player.currentTime().seconds > 62.25 }
        await third.finish()
        guard let journal = library.history(for: pilot) else { throw Failure.crossTalk }
        await journal.flush()
        guard journal.positions.isEmpty && !journal.networkFailed else { throw Failure.playback }
        try await Jellyfin(emby).setFavourite(pilot.itemID, saved: true)
        await library.disconnect(connection: emby.id)
        guard library.servers.count == 2, try await vault.restore(.emby) == nil else { throw Failure.crossTalk }
        print("Emby sign-in, scoped episode, MP4 resume, acknowledged stop, favourite and removal passed")
        try await gate(b, "slow")
        let delayed = Task { await library.refresh(connection: b.id) }
        try await wait { library.busy.contains(b.id) }
        let player = Playback()
        player.player.isMuted = true
        player.history = { library.history(for: $0) }
        player.play(.film(first, a))
        try await wait { player.ready || player.issue != nil }
        guard player.ready, player.ticket?.item.id == first.id, library.busy.contains(b.id),
            abs(player.player.currentTime().seconds - 1122) < 3 else { throw Failure.playback }
        await player.finish()
        try await gate(b, "release")
        await delayed.value
        print("A played at 18:42 while B was waiting")
        player.play(.channel(channels[0], liveA))
        try await wait { player.ready || player.issue != nil }
        guard player.ready else { throw Failure.playback }
        player.queueChannel(channels[1], account: liveB)
        try await wait { player.selectedChannelID == channels[1].id && player.ready }
        guard player.previousChannelID == channels[0].id else { throw Failure.guide }
        for _ in 0..<4 { player.returnToPrevious(in: library) }
        try await wait { player.selectedChannelID == channels[0].id && player.ready }
        guard player.previousChannelID == channels[1].id else { throw Failure.guide }
        await player.finish()
        print("Rapid Last Channel requests returned to the previous successful tune")
        try await gate(a, "partial")
        await library.refresh(connection: a.id)
        guard library.failures[a.id] == .invalidData, library.films.count == 2 else { throw Failure.stale }
        try await gate(a, "revoked")
        await library.refresh(connection: a.id)
        guard library.failures[a.id] == .rejected, library.films.map(\.id) == [second.id],
            library.artwork(for: first) == nil, library.account(for: first) == nil else { throw Failure.stale }
        let hidden = try await Vault(service: service).restore(connection: a.id)
        guard hidden?.1.accessRevoked == true else { throw Failure.stale }
        try await gate(a, "normal")
        try await library.renew(password: "test", for: a)
        guard library.films.count == 2 else { throw Failure.stale }
        try await gate(a, "empty")
        await library.refresh(connection: a.id)
        guard library.failures[a.id] == nil, library.films.count == 1 else { throw Failure.stale }
        try await gate(a, "normal")
        await library.refresh(connection: a.id)
        print("Incomplete pages preserved the index, revocation hid A, complete empty sync removed only A titles")
        try await gate(a, "slow")
        let cancelled = Task { await library.refresh(connection: a.id) }
        try await wait { library.busy.contains(a.id) }
        cancelled.cancel()
        try await gate(a, "release")
        await cancelled.value
        guard library.failures[a.id] == nil, library.films.count == 2 else { throw Failure.stale }
        try await gate(a, "slow")
        let late = Task { await library.refresh(connection: a.id) }
        try await wait { library.busy.contains(a.id) }
        try await Task.sleep(for: .milliseconds(150))
        await library.disconnect(connection: a.id)
        await library.disconnect(connection: liveA.id)
        try await gate(a, "release")
        await late.value
        guard library.connections[a.id] == nil, library.libraries[a.id] == nil, library.history(for: first) == nil,
            library.failures[a.id] == nil, library.artwork(for: first) == nil else { throw Failure.stale }
        guard let defaults = UserDefaults(suiteName: service) else { throw Failure.stale }
        defer { defaults.removePersistentDomain(forName: service) }
        let cold = Library(vault: Vault(service: service), defaults: defaults)
        await cold.restore()
        guard cold.ordered.count == 2, cold.films.map(\.id) == [second.id], cold.resumed.first?.position == 370,
            cold.favourites.map(\.id) == [channels[1].id], cold.channels.count == 1 else { throw Failure.stale }
        print("Removal during delayed refresh left only B and B Sports on relaunch")
        let path = URL(fileURLWithPath: CommandLine.arguments[3])
        let local = try await FileLibrary(opening: path)
        guard let video = local.index.videos.first else { throw Failure.catalogue }
        cold.store(local)
        let file = try await local.open(video)
        player.fileProgress = { cold.recordFile($0, seconds: $1) }
        player.play(.file(file), at: 1122, startPaused: true)
        try await wait { player.ready || player.issue != nil }
        guard player.ready && abs(player.currentTime - 1122) < 1 else { throw Failure.playback }
        await player.finish()
        await cold.flushFiles()
        let stored = try await Vault(service: service).fileLibraries()
        guard let location = stored.first else { throw Failure.stale }
        let restored = try await location.open(video)
        guard abs(restored.item.position - 1122) < 1 else { throw Failure.playback }
        player.play(.file(restored), startPaused: true)
        try await wait { player.ready || player.issue != nil }
        guard player.ready, abs(player.currentTime - 1122) < 1 else { throw Failure.playback }
        await player.finish()
        cold.removeFiles(location.id)
        await cold.flushFiles()
        guard try await vault.fileLibraries().isEmpty, FileManager.default.fileExists(atPath: path.path) else {
            throw Failure.stale
        }
        print("Reopened the encrypted file bookmark, resumed at 18:42 and removed only the local index")
        try await wait { cold.busy.isEmpty }
        let primary = cold.profile
        try await cold.editProfile(existing: false, name: "Guest", currentPIN: "", pin: "4201")
        guard let guest = cold.profiles.last, guest.protected else { throw Failure.stale }
        let locked = Library(vault: vault, defaults: defaults)
        await locked.restore()
        guard locked.selectingProfile && locked.connections.isEmpty && locked.films.isEmpty else { throw Failure.crossTalk }
        player.queue.add(second)
        defaults.set("fr", forKey: "playback.audio")
        do {
            try await cold.switchProfile(to: guest, pin: "0000", playback: player)
            throw Failure.crossTalk
        } catch ProfileError.incorrect {}
        guard cold.profile == primary, cold.films.count == 1 else { throw Failure.stale }
        try await gate(b, "slow")
        let outstanding = Task { await cold.refresh(connection: b.id) }
        try await wait { cold.busy.contains(b.id) }
        try await Task.sleep(for: .milliseconds(150))
        try await cold.switchProfile(to: guest, pin: "4201", playback: player)
        try await gate(b, "release")
        await outstanding.value
        guard cold.profile == guest, cold.films.isEmpty, cold.channels.isEmpty, cold.journals.isEmpty,
            cold.favourites.isEmpty, cold.busy.isEmpty, cold.fileLibraries.isEmpty, player.queue.items.isEmpty,
            defaults.string(forKey: "playback.audio") == nil else { throw Failure.crossTalk }
        defaults.set("en", forKey: "playback.audio")
        try await cold.switchProfile(to: primary, pin: "", playback: player)
        try await wait { cold.busy.isEmpty }
        guard cold.films.first?.id == second.id, player.queue.items.first?.id == second.id,
            defaults.string(forKey: "playback.audio") == "fr" else { throw Failure.crossTalk }
        cold.hide(second, hidden: true)
        player.queue.clear()
        try await Task.sleep(for: .milliseconds(150))
        try await cold.switchProfile(to: guest, pin: "4201", playback: player)
        guard defaults.string(forKey: "playback.audio") == "en", cold.hiddenFilms.isEmpty else { throw Failure.crossTalk }
        try await cold.switchProfile(to: primary, pin: "", playback: player)
        guard cold.hiddenFilms.first?.id == second.id, cold.films.isEmpty else { throw Failure.crossTalk }
        cold.hide(second, hidden: false)
        try await wait { cold.busy.isEmpty }
        print("Wrong PIN kept Main active. Profile switch isolated a delayed refresh, queue, preferences and hidden titles")

        try await gate(b, "deny")
        cold.download(second)
        try await wait { cold.received[second.id] == nil }
        guard cold.downloadErrors[second.id] == DownloadError.permission.localizedDescription,
            cold.offlineCopies.isEmpty else { throw Failure.crossTalk }
        try await gate(b, "normal")
        cold.download(second)
        try await wait { cold.received[second.id] == nil }
        if let message = cold.downloadErrors[second.id] { print("Download error", message) }
        guard let copy = cold.offlineCopies.first, copy.digest != nil else { throw Failure.playback }
        try await gate(b, "offline")
        let download = try await cold.openDownload(copy)
        player.history = { cold.history(for: $0) }
        player.play(.file(download), at: 1122, startPaused: true)
        try await wait { player.ready || player.issue != nil }
        guard player.ready && abs(player.currentTime - 1122) < 1 else { throw Failure.playback }
        await player.finish()
        let offline = Library(vault: Vault(service: service), defaults: defaults)
        await offline.restore()
        try await offline.switchProfile(to: primary, pin: "", playback: player)
        try await Task.sleep(for: .milliseconds(150))
        try await wait { offline.busy.isEmpty }
        guard let saved = offline.offlineCopies.first else { throw Failure.stale }
        let reopened = try await offline.openDownload(saved)
        guard abs(reopened.item.position - 1122) < 1 else { throw Failure.stale }
        player.history = { offline.history(for: $0) }
        player.play(.file(reopened), startPaused: true)
        try await wait { player.ready || player.issue != nil }
        guard player.ready, abs(player.currentTime - 1122) < 1, player.ticket?.audio.first?.Language == "fra" else {
            throw Failure.playback
        }
        await player.finish()
        try await gate(b, "normal")
        await offline.refresh(connection: b.id)
        guard offline.history(for: second)?.positions.isEmpty == true,
            let resumed = offline.films.first, abs(resumed.position - 1122) < 1 else { throw Failure.stale }
        try await offline.removeDownload(saved)
        guard offline.offlineCopies.isEmpty && !FileManager.default.fileExists(atPath: reopened.url.path) else {
            throw Failure.stale
        }
        print("Download policy denied, then allowed. Offline copy resumed at 18:42 after restart, synced to B and deleted")
    }
}
