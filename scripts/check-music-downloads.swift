// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Security

extension CheckMusic {
    /// Two libraries deliberately have identical server-side IDs and titles.
    /// The local files, grants, queue and reader identities must stay distinct.
    static func checkDownloads() async throws {
        let suite = "test.kater.trip." + UUID().uuidString
        let folder = URL.applicationSupportDirectory.appending(component: suite)
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: suite] as CFDictionary)
            try? FileManager.default.removeItem(at: folder)
        }
        let probe = Probe(suite)
        let music = await probe.session()
        let login = MusicCredential.password(username: "demo", password: "demo")
        let first = try await music.accounts.save(service: .droppedNeedle, address: origin + "/travel-a", credential: login)
        let second = try await music.accounts.save(service: .navidrome, address: origin + "/travel-b", credential: login)
        let local = music.accounts.downloads
        for connection in [first, second] {
            guard let client = music.accounts.client(for: connection.id),
                  let album = try await client.newestAlbums(limit: 1).first,
                  let selection = MusicDownload.Selection(id: album.id, name: album.name,
                      tracks: try await client.tracks(in: album.id)) else { throw Failure.fixture }
            local.begin(selection, music: music)
            try await wait { local.running == nil }
            guard local.collections.contains(where: { $0.id == album.id && $0.complete }) else { throw Failure.fixture }
        }
        guard local.availableFiles.count == 6, let album = local.collections.first(where: { $0.id.scope == first.scope })
        else { throw Failure.order }

        // Force renewal while a stream probe is outstanding. The old reply
        // must not show an error, restart playback or change the selected login.
        music.start(album.selection.tracks, at: 1, collection: nil)
        try await wait { try await fixture("pending") == Data("yes".utf8) }
        let occurrence = music.queue.current?.id
        try await music.accounts.renew(first, secret: "demo")
        music.renewed(first)
        _ = try await fixture("release")
        try await wait { !music.loading }
        guard music.issue == nil, !music.playing, music.queue.current?.id == occurrence else { throw Failure.replacement }
        music.play()
        try await wait { music.playing && music.elapsed > 0.1 }

        let item = album.available[1]
        music.start(album.available, at: 1, collection: nil)
        try await wait { music.playing && music.elapsed > 0.1 }
        music.seek(14)
        try await wait { music.elapsed > 14.1 }
        music.toggleSaved(item)
        try await music.accounts.renew(first, secret: "demo")
        music.renewed(first)
        guard music.playing, music.accounts.selectedID == second.id, music.saved.first?.localCopy == nil
        else { throw Failure.handoff }
        music.pause()
        let position = music.elapsed
        await music.suspend()
        _ = try await fixture("travel/travel-a/offline")
        _ = try await fixture("travel/travel-b/offline")

        // Backgrounding at this point used to write an empty queue while the
        // six originals were being verified, before the session had been read.
        let switching = probe.makePlayer()
        let began = ContinuousClock.now
        await switching.restore()
        let ready = ContinuousClock.now
        guard !switching.accounts.loading, !switching.accounts.connections.isEmpty,
              switching.accounts.selectedID == second.id else { throw Failure.fixture }
        if switching.accounts.downloads.checking {
            guard switching.current == nil else { throw Failure.restore }
        }
        switching.checkpoint()
        await switching.accounts.downloads.whenChecked()
        try await wait { switching.current?.localCopy == item.localCopy }
        print("Profile ready after \(began.duration(to: ready)), local queue ready after \(began.duration(to: .now)).")
        guard switching.current?.localCopy == item.localCopy, switching.elapsed == position,
              switching.accounts.selectedID == second.id else { throw Failure.restore }
        await switching.suspend()
        let check = await probe.session()
        try await wait { check.current?.localCopy == item.localCopy }
        guard check.current?.localCopy == item.localCopy, check.elapsed == position,
              check.accounts.selectedID == second.id, let client = check.accounts.client(for: first.id)
        else { throw Failure.restore }

        _ = try await fixture("travel/travel-a/ready")
        let before = check.queue.current?.id
        let stream = try await client.stream(item.libraryReference)
        let file = try await check.accounts.stream(item, using: client)
        check.start(album.available, at: 1, collection: nil, prepared: stream)
        check.start(album.selection.tracks, at: 1, collection: nil, prepared: file)
        guard check.queue.current?.id == before, !check.loading, !check.playing else { throw Failure.replacement }
        check.start(album.available, at: 1, collection: nil, prepared: file)
        try await wait { check.playing && check.elapsed > 0.1 }
        try await check.accounts.remove(second.id)
        check.accountsChanged()
        guard check.playing, check.accounts.downloads.availableFiles.count == 3 else { throw Failure.order }
        await check.suspend()
        print("Two libraries, overlapping renewal, background during offline launch and prepared file identity passed.")
    }
}
