import Foundation
import Testing
@testable import MediaCore

struct CloudSyncTests {
    @Test func reconnectAfterMixedOfflineEdits() throws {
        let profile = CloudProfile(name: "Robin")
        var directory = CloudDirectory(owner: "A")
        var phone = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        var peer = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        let source = CloudKey(.connection, "lineup")
        let star = CloudKey(.star, "lineup", "one")
        let alias = CloudKey(.alias, "lineup", "sport")
        let pin = CloudKey(.pin, "lineup", "sport")
        let saved = CloudKey(.saved, "catalogue", "original")
        let rows = CloudKey.preference(.rows)
        let position = CloudKey(.position, UUID().uuidString, "edition")
        var here = CloudSnapshot()
        here.set(source, .source(.playlist))
        here.set(star, .marked)
        here.set(alias, .label("Matches"))
        here.set(pin, nil)
        here.set(saved, .marked)
        here.set(rows, .preference(.text("New Movies|New TV Shows")))
        here.set(position, .position(1122))
        let first = try CloudPlan(local: here, remote: profile, link: phone, device: .phone)
        #expect(first.result.records[position] == nil)
        try directory.replace(first.result, creating: true)
        let previous = directory
        phone.acknowledged = first.applied
        peer.acknowledged = first.applied
        peer.revision = directory.revision

        // The peer changes a pin and Home order while the phone deletes a star and alias.
        var away = here
        away.set(pin, .marked)
        away.set(rows, .preference(.text("New TV Shows|New Movies")))
        here.set(star, nil)
        here.set(alias, nil)
        here.set(rows, .preference(.text("New Movies")))
        let changed = try CloudPlan(local: here, remote: first.result, link: phone, device: .phone)
        #expect(changed.uploads == [star, alias, rows])
        try directory.replace(changed.result)
        let restored = try JSONDecoder().decode(CloudLink.self, from: JSONEncoder().encode(peer))
        try restored.check(directory, localID: peer.local)
        let preview = try CloudPlan(local: away, remote: changed.result, link: restored, device: .mac)
        #expect(preview.conflicts == [rows])
        #expect(preview.uploads == [pin])
        #expect(preview.applied[rows] == nil)
        #expect(preview.applied[star] == changed.result.records[star])
        #expect(preview.applied[alias] == changed.result.records[alias])
        #expect(preview.applied[saved] == first.result.records[saved])
        #expect(directory.profiles[profile.id] == changed.result)

        let accepted = try CloudPlan(local: away, remote: changed.result, link: restored,
            device: .mac, choices: [rows: .remote])
        #expect(accepted.conflicts.isEmpty && accepted.uploads == [pin])
        #expect(accepted.applied[rows]?.value == here.values[rows])
        #expect(accepted.result.records[pin]?.value == .marked)
        try directory.replace(accepted.result)
        peer.acknowledged.merge(accepted.applied) { _, latest in latest }
        peer.revision = directory.revision
        #expect(throws: CloudFailure.changed) { try peer.check(previous, localID: peer.local) }
        #expect(throws: CloudFailure.account) { try peer.check(directory, localID: phone.local) }

        // Access to the playlist lapses. Only the unrelated library and preferences are available.
        var disconnected = CloudSnapshot()
        disconnected.set(saved, .marked)
        disconnected.set(rows, here.values[rows])
        let partial = try CloudPlan(local: disconnected, remote: accepted.result, link: peer, device: .mac)
        #expect(partial.unavailable == [source, pin])
        #expect(partial.uploads.isEmpty && partial.result == accepted.result)
        here.set(pin, .marked)
        let replay = try CloudPlan(local: here, remote: accepted.result, link: peer, device: .mac)
        #expect(replay.uploads.isEmpty && replay.conflicts.isEmpty && replay.unavailable.isEmpty)
        #expect(replay.result == accepted.result)
    }

    @Test func profileIsolationAndDeletion() throws {
        var directory = CloudDirectory(owner: "A")
        let one = CloudProfile(name: "Robin")
        let two = CloudProfile(name: "Robin")
        try directory.replace(one, creating: true)
        try directory.replace(two, creating: true)
        let phone = UUID()
        var link = CloudLink(owner: "A", local: phone, remote: one.id, categories: CloudCategory.initial)
        try link.check(directory, localID: phone)
        #expect(throws: CloudFailure.account) { try link.check(directory, localID: UUID()) }
        #expect(throws: CloudFailure.account) { try link.check(CloudDirectory(owner: "B"), localID: phone) }
        let old = directory
        directory.remove(one.id)
        #expect(directory.profiles == [two.id: two])
        #expect(throws: CloudFailure.removed) { try directory.replace(one) }
        #expect(throws: CloudFailure.removed) { try link.check(directory, localID: phone) }
        link.revision = directory.revision
        #expect(throws: CloudFailure.changed) { try link.check(old, localID: phone) }
    }

    @Test func offlinePeerAndDuplicateDelivery() throws {
        let profile = CloudProfile(name: "Robin")
        var phone = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        var tv = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        let key = CloudKey(.connection, "fiction")
        var state = CloudSnapshot()
        state.set(key, .source(.plex))
        let first = try CloudPlan(local: state, remote: profile, link: phone, device: .phone)
        phone.acknowledged = first.applied
        tv.acknowledged = first.applied
        let absent = try CloudPlan(local: .init(), remote: first.result, link: tv, device: .tv)
        #expect(absent.unavailable == [key] && absent.result == first.result)
        var deleted = state
        deleted.set(key, nil)
        let next = try CloudPlan(local: deleted, remote: first.result, link: phone, device: .phone)
        let retry = try CloudPlan(local: state, remote: next.result, link: tv, device: .tv)
        #expect(retry.applied[key]?.value == nil && retry.uploads.isEmpty)
        tv.acknowledged = retry.applied
        let repeated = try CloudPlan(local: deleted, remote: next.result, link: tv, device: .tv)
        #expect(repeated.result == next.result && repeated.uploads.isEmpty)
        tv.suspended = true
        #expect(throws: CloudFailure.locked) {
            try CloudPlan(local: state, remote: next.result, link: tv, device: .tv)
        }
    }
}

extension CloudSyncTests {
    @Test func sourceIdentityAndSafeEncoding() throws {
        func server(_ user: String) throws -> Account {
            try Account(source: .jellyfin, address: "https://nord.example", username: "viewer",
                secret: "session-secret", userID: user, name: "Nord")
        }
        let profile = CloudProfile(name: "Robin")
        var link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        let one = try server("user-a"), second = try server("user-b"), other = try server("user-a")
        let scope = try profile.sourceReference(one)
        #expect(try profile.sourceReference(other) == scope)
        #expect(try profile.sourceReference(second) != scope)
        #expect(try CloudProfile(name: "Robin").sourceReference(one) != scope)
        var snapshot = CloudSnapshot()
        snapshot.sources([one, second, other], profile: profile, link: link)
        #expect(snapshot.matches.count == 1 && snapshot.ambiguous[scope]?.count == 2)
        link.bindings[scope] = other.id
        var paired = CloudSnapshot()
        paired.sources([one, second, other], profile: profile, link: link)
        #expect(paired.matches[scope] == other.id)
        let plan = try CloudPlan(local: paired, remote: profile, link: link, device: .phone)
        let payload = String(decoding: try JSONEncoder().encode(plan.result), as: UTF8.self)
        for word in ["nord.example", "viewer", "session-secret", "user-a", "user-b", one.id.uuidString] {
            #expect(!payload.contains(word))
        }

        // A missing explicit binding must never fall back to a similarly
        // named source, even if only one local option remains.
        link.acknowledged = plan.applied
        var partial = CloudSnapshot()
        partial.sources([one, second], profile: plan.result, link: link)
        #expect(partial.ambiguous[scope] == [one.id] && partial.matches[scope] == nil)
        let deferred = try CloudPlan(local: partial, remote: plan.result, link: link, device: .phone)
        #expect(deferred.unavailable == [CloudKey(.connection, scope)])
        #expect(deferred.uploads.isEmpty && deferred.result == plan.result)
        link.bindings[scope] = one.id
        var restored = CloudSnapshot()
        restored.sources([one, second], profile: plan.result, link: link)
        let replay = try CloudPlan(local: restored, remote: plan.result, link: link, device: .phone)
        #expect(restored.matches[scope] == one.id && replay.unavailable.isEmpty && replay.uploads.isEmpty)
    }
}

extension CloudSyncTests {
    @Test func preferencePreviewConflictAndReset() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("de", forKey: "language.interface")
        defaults.set("de", forKey: "playback.audio")
        defaults.set("New Movies|New TV Shows|Future Row", forKey: "browse.rows")
        defaults.set("TV Shows", forKey: "browse.search")
        defaults.set(false, forKey: "playback.autoplay")
        defaults.set("forced", forKey: "playback.subtitles")
        defaults.set("local", forKey: "playback.player")
        var state = CloudSnapshot()
        state.readPreferences(defaults)
        #expect(state.values.count == 5)
        let profile = CloudProfile(name: "Robin")
        var link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: [.preferences])
        let first = try CloudPlan(local: state, remote: profile, link: link, device: .mac)
        defaults.set("en", forKey: "playback.audio")
        state.readPreferences(defaults)
        let key = CloudKey.preference(.audio)
        let preview = try CloudPlan(local: state, remote: first.result, link: link, device: .phone)
        #expect(preview.conflicts == [key] && preview.applied[key] == nil)
        #expect(defaults.string(forKey: "playback.audio") == "en")
        let chosen = try CloudPlan(local: state, remote: first.result, link: link, device: .phone, choices: [key: .remote])
        chosen.applyPreferences(to: defaults)
        #expect(defaults.string(forKey: "playback.audio") == "de")
        link.acknowledged = chosen.applied
        state.readPreferences(defaults)
        var reset = state
        reset.set(key, nil)
        let edit = try CloudPlan(local: reset, remote: chosen.result, link: link, device: .mac)
        let receive = try CloudPlan(local: state, remote: edit.result, link: link, device: .phone)
        receive.applyPreferences(to: defaults)
        #expect(defaults.object(forKey: "playback.audio") == nil)
        #expect(defaults.string(forKey: "language.interface") == "de")
        #expect(defaults.string(forKey: "playback.player") == "local")
        #expect(defaults.string(forKey: "browse.rows") == "New Movies|New TV Shows|Future Row")
        #expect(defaults.string(forKey: "browse.search") == "TV Shows")
        #expect(defaults.object(forKey: "playback.autoplay") as? Bool == false)
        #expect(defaults.string(forKey: "playback.subtitles") == "forced")
    }
}

extension CloudSyncTests {
    @Test func liveProviderIsolationAndOfflineRemoval() throws {
        func playlist(_ name: String) throws -> Account {
            try Account(source: .playlist, address: "https://tv.example/" + name + "?token=private")
        }
        let a = try playlist("a"), b = try playlist("a"), c = try playlist("b")
        func shelf(_ account: Account) throws -> Shelf {
            var value = Shelf()
            value.channels = try IPTV(account).parse(Data("#EXTM3U\n#EXTINF:-1 tvg-id=\"abc\" group-title=\"Sport\",One\n1.ts".utf8)).channels
            return value
        }
        let profile = CloudProfile(name: "Robin")
        let scope = try profile.sourceReference(a)
        let group = try LiveGroup.key(#require(shelf(a).channels.first))
        var local = try shelf(a)
        local.favourites = [try #require(local.channels.first?.id)]
        var options = LivePreferences()
        options.pinned = [group]
        options.organisation.aliases[group] = "Matches"
        options.organisation.hidden = [group]
        options.organisation.order = [group]
        var link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: [.sources])
        var phone = CloudSnapshot()
        phone.sources([a], profile: profile, link: link)
        phone.readLive(scope: scope, account: a, shelf: local, live: options, profile: profile)
        let first = try CloudPlan(local: phone, remote: profile, link: link, device: .phone)
        let bytes = String(decoding: try JSONEncoder().encode(first.result), as: UTF8.self)
        #expect(!bytes.contains("tv.example") && !bytes.contains("1.ts") && !bytes.contains("token"))
        var tv = CloudSnapshot()
        tv.sources([b, c], profile: first.result, link: link)
        tv.readLive(scope: scope, account: b, shelf: try shelf(b), live: .init(), profile: first.result)
        let incoming = try CloudPlan(local: tv, remote: first.result, link: link, device: .tv)
        var stars = Set<String>()
        var prefs = LivePreferences()
        incoming.applyLive(snapshot: tv, scope: scope, stars: &stars, live: &prefs)
        let target = try #require(shelf(b).channels.first)
        #expect(stars == [target.id] && prefs.pinned == [LiveGroup.key(target)])
        #expect(prefs.organisation.aliases[LiveGroup.key(target)] == "Matches")
        #expect(prefs.organisation.order == prefs.pinned && prefs.organisation.hidden == Set(prefs.pinned))
        link.acknowledged = first.applied
        local.favourites = []
        phone.readLive(scope: scope, account: a, shelf: local, live: options, profile: first.result)
        let removed = try CloudPlan(local: phone, remote: first.result, link: link, device: .phone)
        var refreshed = try shelf(b)
        refreshed.favourites = stars
        tv.readLive(scope: scope, account: b, shelf: refreshed, live: prefs, profile: removed.result)
        let delayed = try CloudPlan(local: tv, remote: removed.result, link: link, device: .tv)
        delayed.applyLive(snapshot: tv, scope: scope, stars: &stars, live: &prefs)
        #expect(stars.isEmpty)
    }
}

extension CloudSyncTests {
    @Test func libraryIsolationAndRescan() throws {
        let profile = CloudProfile(name: "Robin")
        let account = try Account(source: .jellyfin, address: "https://nord.example", secret: "secret", userID: "one")
        let other = try Account(source: .jellyfin, address: "https://nord.example", secret: "second", userID: "one")
        let scope = try profile.sourceReference(account)
        let link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: [.library])
        func films(_ account: Account) -> [Film] {
            ["original", "remake", "extended"].map { id in
                Film(id: account.mediaID(id), itemID: id, title: "Northwind", series: nil, seriesID: nil,
                    episode: nil, overview: "", position: 0, duration: 7200, imageID: nil,
                    year: id == "original" ? 1978 : 2018, played: false)
            }
        }
        var a = Shelf()
        a.films = films(account)
        a.savedTitles = ["original"]
        a.matchCorrections = ["extended": .separate]
        a.groups = [LibraryGroup(name: "Winter", series: false, order: ["extended", "original"])]
        var here = CloudSnapshot()
        here.sources([account], profile: profile, link: link)
        here.readTitles(scope: scope, shelf: a, profile: profile)
        let first = try CloudPlan(local: here, remote: profile, link: link, device: .mac)
        var b = Shelf()
        b.films = films(other)
        b.savedTitles = ["remake"]
        var there = CloudSnapshot()
        there.sources([other], profile: profile, link: link)
        there.readTitles(scope: scope, shelf: b, profile: first.result)
        let receive = try CloudPlan(local: there, remote: first.result, link: link, device: .tv)
        #expect(receive.applyTitles(snapshot: there, scope: scope, shelf: &b))
        #expect(b.effectiveSavedTitles == ["original", "remake"] && b.savedTitles == ["remake"])
        #expect(b.matchCorrections?["extended"] == .separate)
        #expect(b.groups?.first?.order == ["extended", "original"])
        b.films.removeLast()
        var missing = CloudSnapshot()
        missing.sources([other], profile: profile, link: link)
        missing.readTitles(scope: scope, shelf: b, profile: receive.result)
        let rescan = try CloudPlan(local: missing, remote: receive.result, link: link, device: .tv)
        #expect(rescan.unavailable.count == 2 && rescan.uploads.isEmpty)

        var connected = link
        connected.acknowledged = receive.applied
        b.accessRevoked = true
        var revoked = CloudSnapshot()
        revoked.sources([other], profile: receive.result, link: connected)
        revoked.readTitles(scope: scope, shelf: b, profile: receive.result)
        let denied = try CloudPlan(local: revoked, remote: receive.result, link: connected, device: .tv)
        #expect(denied.uploads.isEmpty && denied.unavailable.count == 4 && revoked.addresses.isEmpty)

        // Removing the collection during the outage leaves the unrelated
        // watchlist and the manual edition correction available on return.
        a.groups = []
        var edit = CloudSnapshot()
        edit.sources([account], profile: receive.result, link: connected)
        edit.readTitles(scope: scope, shelf: a, profile: receive.result)
        var peer = link
        peer.acknowledged = first.applied
        let removed = try CloudPlan(local: edit, remote: receive.result, link: peer, device: .mac)
        #expect(removed.uploads.map(\.kind) == [.collection])
        b.accessRevoked = false
        b.films = films(other)
        var reconnected = CloudSnapshot()
        reconnected.sources([other], profile: removed.result, link: connected)
        reconnected.readTitles(scope: scope, shelf: b, profile: removed.result)
        let delivered = try CloudPlan(local: reconnected, remote: removed.result, link: connected, device: .tv)
        #expect(delivered.applyTitles(snapshot: reconnected, scope: scope, shelf: &b))
        #expect(delivered.uploads.isEmpty && delivered.conflicts.isEmpty && b.groups?.isEmpty == true)
        #expect(b.effectiveSavedTitles == ["original", "remake"] && b.matchCorrections?["extended"] == .separate)
        let payload = String(decoding: try JSONEncoder().encode(receive.result), as: UTF8.self)
        #expect(!payload.contains("Northwind") && !payload.contains("extended"))
    }
}

#if os(macOS)
extension CloudSyncTests {
    @Test func mappedFilesRewindCompletionAndDifferentCut() async throws {
        let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func folder(_ name: String) async throws -> FileLibrary {
            let path = root.appending(component: name)
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 8192).write(to: path.appending(component: "Northwind.mp4"))
            try Data(repeating: 2, count: 8192).write(to: path.appending(component: "Northwind Extended.mp4"))
            return try await FileLibrary(opening: path)
        }
        var a = try await folder("First")
        var b = try await folder("Second")
        let edition = try #require(a.index.videos.first?.id)
        let cut = try #require(a.index.videos.last?.id)
        #expect(a.id != b.id && edition != cut)
        let profile = CloudProfile(name: "Robin")
        let scope = UUID().uuidString
        var link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        #expect(!link.categories.contains(.files))
        link.categories.insert(.files)
        func snapshot(_ folder: FileLibrary, _ profile: CloudProfile) -> CloudSnapshot {
            var state = CloudSnapshot()
            state.readFolder(folder, scope: scope, profile: profile)
            return state
        }
        a.index.choices[edition, default: .init()].seconds = 1122
        let first = try CloudPlan(local: snapshot(a, profile), remote: profile, link: link, device: .mac)
        let payload = String(decoding: try JSONEncoder().encode(first.result), as: UTF8.self)
        #expect(!payload.contains("Northwind") && !payload.contains("First") && !payload.contains(root.path))
        let local = snapshot(b, first.result)
        let incoming = try CloudPlan(local: local, remote: first.result, link: link, device: .phone)
        #expect(incoming.applyPositions(snapshot: local, folder: &b))
        #expect(b.index.choices[edition]?.seconds == 1122 && b.index.choices[cut] == nil)
        link.acknowledged = incoming.applied
        b.index.choices[edition]?.seconds = 370
        a.index.choices[edition]?.seconds = 1250
        let newer = try CloudPlan(local: snapshot(a, first.result), remote: first.result, link: link, device: .mac)
        let offline = snapshot(b, newer.result)
        let conflict = try CloudPlan(local: offline, remote: newer.result, link: link, device: .phone)
        let key = try #require(conflict.conflicts.first)
        #expect(!conflict.applyPositions(snapshot: offline, folder: &b))
        // A deferred conflict must survive reopening the link, even when the folder is unavailable.
        let reopened = try JSONDecoder().decode(CloudLink.self, from: JSONEncoder().encode(link))
        let missing = try CloudPlan(local: .init(), remote: newer.result, link: reopened, device: .phone)
        #expect(missing.unavailable.contains(key) && missing.uploads.isEmpty)
        let deferred = try CloudPlan(local: offline, remote: newer.result, link: reopened, device: .phone)
        #expect(deferred.conflicts == [key] && deferred.result == newer.result)
        #expect(b.index.choices[edition]?.seconds == 370)
        let keepRemote = try CloudPlan(local: offline, remote: newer.result, link: reopened,
            device: .phone, choices: [key: .remote])
        var alternative = b
        #expect(keepRemote.applyPositions(snapshot: offline, folder: &alternative))
        #expect(alternative.index.choices[edition]?.seconds == 1250 && alternative.index.choices[cut] == nil)
        let chosen = try CloudPlan(local: offline, remote: newer.result, link: link, device: .phone, choices: [key: .local])
        link.acknowledged = newer.applied
        let other = snapshot(a, chosen.result)
        let rewind = try CloudPlan(local: other, remote: chosen.result, link: link, device: .mac)
        #expect(rewind.applyPositions(snapshot: other, folder: &a))
        #expect(a.index.choices[edition]?.seconds == 370)
        link.acknowledged = rewind.applied
        a.index.choices[edition]?.seconds = 0
        let end = try CloudPlan(local: snapshot(a, rewind.result), remote: rewind.result, link: link, device: .mac)
        let last = snapshot(b, end.result)
        let complete = try CloudPlan(local: last, remote: end.result, link: link, device: .phone)
        #expect(complete.applyPositions(snapshot: last, folder: &b))
        #expect(b.index.choices[edition]?.seconds == 0)
        link.acknowledged.merge(complete.applied) { _, latest in latest }
        let repeatDelivery = try CloudPlan(local: snapshot(b, end.result), remote: end.result, link: link, device: .phone)
        #expect(repeatDelivery.uploads.isEmpty && repeatDelivery.conflicts.isEmpty)
        #expect(repeatDelivery.result == end.result && b.index.choices[cut] == nil)
    }
}
#endif
