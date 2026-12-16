import CryptoKit
import Foundation
import Testing

@testable import MediaCore

struct ConfigurationTests {
    private let key = SymmetricKey(size: .bits256)
    private let playlist = "https://tv.example/list?access=playlist-secret"
    private let guide = "https://tv.example/guide/xmltv-secret.xml"

    private func snapshot(
        _ accounts: [Account] = [], stars: [String] = [], temporary: Set<Source> = [],
        preferences: [String: Any] = [:]
    ) throws -> ConfigurationSnapshot {
        let suite = "kater.transfer." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for (field, value) in preferences { defaults.set(value, forKey: field) }
        var shelves = [Source: Shelf]()
        for account in accounts {
            var shelf = Shelf()
            shelf.favourites = Set(stars)
            shelf.savedTitles = ["watchlist-marker"]
            shelf.resumeIDs = ["position-marker"]
            shelves[account.source] = shelf
        }
        return try ConfigurationSnapshot(
            accounts: Dictionary(uniqueKeysWithValues: accounts.map { ($0.source, $0) }),
            shelves: shelves, temporary: temporary, defaults: defaults, matchingKey: key)
    }

    private func jellyfin(user: String = "user1", path: String = "jellyfin") throws -> Account {
        try Account(
            source: .jellyfin, address: "https://media.example/" + path,
            username: "test-viewer", secret: "session-secret", userID: user)
    }

    private func channels(_ account: Account) throws -> [String] {
        let list = """
            #EXTM3U
            #EXTINF:-1,One
            1.ts
            #EXTINF:-1,Two
            2.ts
            #EXTINF:-1,Three
            3.ts
            """
        return try IPTV(account).parse(Data(list.utf8)).channels.map(\.id)
    }

    private func multi(_ accounts: [Account], temporary: Set<UUID> = [], stars: Bool = false) throws -> ConfigurationSnapshot {
        var shelves = [UUID: Shelf]()
        for account in accounts {
            var shelf = Shelf()
            if stars, account.source == .playlist { shelf.favourites = [try channels(account)[0]] }
            shelves[account.id] = shelf
        }
        let defaults = try #require(UserDefaults(suiteName: "kater.transfer." + UUID().uuidString))
        return try ConfigurationSnapshot(connections: accounts, libraries: shelves, ephemeral: temporary,
            defaults: defaults, matchingKey: key)
    }

    @Test func multiTransferRemapsLocalIDsAndReadsLegacyData() throws {
        let a = try Account(source: .playlist, address: playlist)
        let b = try Account(source: .playlist, address: playlist + "-other", guide: guide)
        let temp = try jellyfin(user: "temporary-user")
        let incoming = try multi([a, b, temp, jellyfin(), jellyfin(user: "user2")], temporary: [temp.id], stars: true)
        let data = try JSONEncoder().encode(incoming)
        let str = String(decoding: data, as: UTF8.self)
        for marker in ["secret", "temporary-user", a.id.uuidString, b.id.uuidString, "tv.example"] {
            #expect(!str.contains(marker))
        }
        let decoded = try JSONDecoder().decode(ConfigurationSnapshot.self, from: data)
        #expect(decoded.version == 2 && decoded.records.count == 4)
        let local = try Account(source: .playlist, address: playlist)
        var target = try multi([local, jellyfin(), jellyfin(user: "user2")])
        let first = ConfigurationImport(from: decoded, into: &target)
        #expect(first.mappedIDs.count == 3)
        #expect(try target.favourites(for: local, matchingKey: key) == [channels(local)[0]])
        var resumed = try JSONDecoder().decode(ConfigurationImport.self, from: JSONEncoder().encode(first))
        let step = try #require(resumed.awaitingAccess.keys.first)
        let access = try Account(source: .playlist, address: playlist + "-other", guide: guide)
        #expect(try !resumed.map(step, to: local, matchingKey: key, into: &target))
        #expect(try resumed.map(step, to: access, matchingKey: key, into: &target))
        #expect(resumed.isComplete)
        #expect(try target.favourites(for: access, matchingKey: key) == [channels(access)[0]])
        let legacy = try snapshot([a], stars: channels(a))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json["records"] = nil
        let old = try JSONDecoder().decode(ConfigurationSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        let upgrade = ConfigurationImport(from: old, into: &target)
        #expect(upgrade.isComplete)
        #expect(try target.favourites(for: local, matchingKey: key).count == 3)
        json["version"] = 99
        #expect(throws: PlaybackIssue.invalidData) {
            try JSONDecoder().decode(ConfigurationSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        }
    }

    @Test func ambiguousMappingsRequireConfirmation() throws {
        let remote = try Account(source: .playlist, address: playlist)
        let local = try Account(source: .playlist, address: playlist)
        let profile = try Account(source: .playlist, address: playlist, id: local.id, profileID: UUID())
        var target = try multi([local, profile])
        var plan = try ConfigurationImport(from: multi([remote], stars: true), into: &target)
        let id = try #require(plan.awaitingAccess.keys.first)
        #expect(plan.awaitingAccess[id]?.candidates.count == 2)
        #expect(try !plan.map(id, to: profile, matchingKey: key, into: &target))
        #expect(try plan.map(id, to: profile, confirmed: true, matchingKey: key, into: &target))
        #expect(try target.favourites(for: local, matchingKey: key).isEmpty)
        #expect(try target.favourites(for: profile, matchingKey: key) == [channels(profile)[0]])
    }

    @Test func snapshotExcludesSecretsTemporarySourcesAndDeviceSettings() throws {
        let movie = try jellyfin()
        let live = try Account(source: .playlist, address: playlist, guide: guide)
        let provider = try Account(
            source: .xtream, address: "https://xtream.example", username: "iptv-user", secret: "iptv-password")
        let config = try snapshot(
            [movie, live, provider], stars: [try channels(live)[0], live.id.uuidString + "/private-url"],
            preferences: [
                "browse.rows": "Up Next|Live Now", "browse.rotate": false, "browse.search": "Channels",
                "playback.audio": "de", "playback.subtitles": "off", "playback.autoplay": true,
                "playback.bitrate": 8192, "playback.transcoding": "always", "other": "random-marker",
            ])
        #expect(config.preferences.count == 6)
        #expect(config.sources[.playlist]?.favourites.count == 1)
        #expect(config.sources[.xtream]?.favourites.isEmpty == true)
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(ConfigurationSnapshot.self, from: data) == config)
        let encoded = String(decoding: data, as: UTF8.self)
        for marker in [
            "session-secret", "playlist-secret", "xmltv-secret", "iptv-password", "iptv-user", "test-viewer",
            "watchlist-marker", "position-marker", "private-url", "random-marker", "bitrate", "transcoding",
            movie.id.uuidString, live.id.uuidString,
        ] {
            #expect(!encoded.contains(marker))
        }
        let saved = try snapshot([movie, live, provider], temporary: [.jellyfin, .xtream])
        #expect(Set(saved.sources.keys) == [.playlist])
    }

    @Test func episodeOptionsKeepExplicitOptOutAndIndependentIntroChoice() throws {
        let empty = try snapshot()
        #expect(empty.preferences[.autoplay] == nil)
        #expect(empty.preferences[.skipIntros] == nil)
        let configured = try snapshot(preferences: ["playback.autoplay": false, "playback.skipIntros": true])
        let decoded = try JSONDecoder().decode(ConfigurationSnapshot.self, from: JSONEncoder().encode(configured))
        #expect(decoded.preferences[.autoplay] == .toggle(false))
        #expect(decoded.preferences[.skipIntros] == .toggle(true))
        let suite = "kater.episodes." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        decoded.applyPreferences(since: empty, to: defaults)
        #expect(defaults.object(forKey: "playback.autoplay") as? Bool == false)
        #expect(defaults.bool(forKey: "playback.skipIntros"))
    }

    @Test func mergeRemapsChannelIDsAndAsksOnlyAboutDifferentChoices() throws {
        let a = try Account(source: .playlist, address: playlist)
        let b = try Account(source: .playlist, address: playlist)
        let first = try channels(a)
        let second = try channels(b)
        let incoming = try snapshot(
            [a, jellyfin()], stars: [first[0], first[1]],
            preferences: ["browse.rotate": true, "playback.audio": "de", "playback.autoplay": true])
        var target = try snapshot(
            [b, jellyfin(path: "jellyfin/")], stars: [second[1], second[2]],
            preferences: ["browse.rotate": true, "playback.audio": "en", "playback.subtitles": "off"])
        let original = target
        var transfer = ConfigurationImport(from: incoming, into: &target)
        #expect(transfer.pending.isEmpty)
        #expect(try target.favourites(for: b, matchingKey: key) == Set(second))
        #expect(Set(transfer.conflicts.keys) == [.audio])
        #expect(transfer.conflicts[.audio]?.local == .text("en"))
        #expect(transfer.conflicts[.audio]?.incoming == .text("de"))
        #expect(target.preferences[.audio] == .text("en"))
        #expect(target.preferences[.subtitles] == .text("off"))
        transfer.resolve(.audio, using: .incoming, into: &target)
        #expect(transfer.isComplete)
        let suite = "kater.apply." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(512, forKey: "playback.bitrate")
        defaults.set(false, forKey: "browse.rotate")
        target.applyPreferences(since: original, to: defaults)
        #expect(defaults.string(forKey: "playback.audio") == "de")
        #expect(defaults.bool(forKey: "playback.autoplay"))
        #expect(!defaults.bool(forKey: "browse.rotate"))
        #expect(defaults.integer(forKey: "playback.bitrate") == 512)
    }

    @Test func incompleteImportSurvivesRestartWithoutReplayingFinishedWork() throws {
        let live = try Account(source: .playlist, address: playlist, guide: guide)
        let incoming = try snapshot(
            [live, jellyfin()], stars: [try channels(live)[0]], preferences: ["playback.subtitles": "en"])
        let local = try Account(source: .xtream, address: "https://provider.test", username: "alex", secret: "test")
        var target = try snapshot([local])
        var transfer = ConfigurationImport(from: incoming, into: &target)
        #expect(target.preferences[.subtitles] == .text("en"))
        #expect(transfer.pending[.playlist]?.needsChoice == false)
        #expect(try !transfer.resume(with: jellyfin(user: "another"), matchingKey: key, into: &target))
        let session = try jellyfin()
        #expect(try transfer.resume(with: session, matchingKey: key, into: &target))
        #expect(Set(target.sources.keys) == [.xtream, .jellyfin])
        let data = try JSONEncoder().encode(transfer)
        #expect(!String(decoding: data, as: UTF8.self).contains("secret"))
        var resumed = try JSONDecoder().decode(ConfigurationImport.self, from: data)
        var afterRestart = try snapshot([local, session], preferences: ["playback.subtitles": "de"])
        let noGuide = try Account(source: .playlist, address: playlist)
        #expect(try !resumed.resume(with: noGuide, matchingKey: key, into: &afterRestart))
        let newAccess = try Account(source: .playlist, address: playlist, guide: guide)
        #expect(try resumed.resume(with: newAccess, matchingKey: key, into: &afterRestart))
        #expect(resumed.isComplete)
        #expect(try !resumed.resume(with: newAccess, matchingKey: key, into: &afterRestart))
        #expect(try afterRestart.favourites(for: newAccess, matchingKey: key) == [channels(newAccess)[0]])
        #expect(afterRestart.preferences[.subtitles] == .text("de"))
        #expect(afterRestart.sources.count == 3)
    }

    @Test func conflictingPlaylistsWaitForChoiceAndMatchingAccess() throws {
        let a = try Account(source: .playlist, address: playlist)
        let b = try Account(source: .playlist, address: playlist + "-other")
        let incoming = try snapshot([b], stars: [try channels(b)[0]])
        var target = try snapshot([a], stars: try channels(a))
        let original = target
        var transfer = ConfigurationImport(from: incoming, into: &target)
        #expect(transfer.pending[.playlist]?.needsChoice == true)
        #expect(transfer.pending[.playlist]?.local?.favourites.count == 3)
        #expect(transfer.pending[.playlist]?.incoming.favourites.count == 1)
        #expect(try !transfer.resume(with: b, matchingKey: key, into: &target))
        var cancelled = transfer
        cancelled.resolve(.playlist, using: .local)
        #expect(cancelled.isComplete)
        #expect(try !cancelled.resume(with: b, matchingKey: key, into: &target))
        transfer.resolve(.playlist, using: .incoming)
        #expect(try !transfer.resume(with: a, matchingKey: key, into: &target))
        #expect(target == original)
        var removed = try snapshot()
        #expect(try !transfer.resume(with: b, matchingKey: key, into: &removed))
        #expect(removed.sources.isEmpty)
        #expect(try transfer.resume(with: b, matchingKey: key, into: &target))
        #expect(target == incoming)
    }

    @Test func newGuidePreservesInterveningFavouriteChanges() throws {
        let current = try Account(source: .playlist, address: playlist)
        let access = try Account(source: .playlist, address: playlist, guide: guide)
        let incoming = try snapshot([access], stars: try channels(access))
        var target = try snapshot([current])
        var transfer = ConfigurationImport(from: incoming, into: &target)
        #expect(transfer.pending[.playlist]?.needsChoice == false)
        #expect(try target.favourites(for: current, matchingKey: key).count == 3)
        target = try snapshot([current], stars: [try channels(current)[2]])
        #expect(try transfer.resume(with: access, matchingKey: key, into: &target))
        #expect(try target.favourites(for: access, matchingKey: key) == [channels(access)[2]])
    }

    @Test func sameProviderDoesNotImplySameAccount() throws {
        func provider(_ username: String, password: String = "test") throws -> Account {
            try Account(source: .xtream, address: "https://provider.test", username: username, secret: password)
        }
        let alex = try provider("alex")
        let incoming = try snapshot([alex, jellyfin(user: "one")], preferences: ["browse.search": "Channels"])
        var target = try snapshot([provider("sam"), jellyfin(user: "two")], preferences: ["browse.search": "Movies"])
        var transfer = ConfigurationImport(from: incoming, into: &target)
        #expect(transfer.pending[.xtream]?.needsChoice == true)
        #expect(transfer.pending[.jellyfin]?.needsChoice == true)
        transfer.resolve(.search, using: .local, into: &target)
        transfer.resolve(.jellyfin, using: .local)
        transfer.resolve(.xtream, using: .incoming)
        let otherKey = SymmetricKey(size: .bits256)
        #expect(try !transfer.resume(with: alex, matchingKey: otherKey, into: &target))
        #expect(try transfer.resume(with: provider("alex", password: "changed"), matchingKey: key, into: &target))
        #expect(transfer.isComplete)
        #expect(target.preferences[.search] == .text("Movies"))
        #expect(target.sources[.xtream] == incoming.sources[.xtream])
        #expect(target.sources[.jellyfin] != incoming.sources[.jellyfin])
    }
}
