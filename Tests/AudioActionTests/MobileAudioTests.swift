// SPDX-License-Identifier: MPL-2.0
#if targetEnvironment(simulator)
    import AppIntents
    import CarPlay
    import MediaCore
    import MediaPlayer
    import XCTest

    @testable import Kater

    @MainActor
    final class MobileAudioTests: XCTestCase {
        enum Problem: Error { case timeout(UInt), setup }

        private func wait(line: UInt = #line, _ complete: () -> Bool) async throws {
            let stop = ContinuousClock.now.advanced(by: .seconds(15))
            while !complete() {
                if ContinuousClock.now >= stop { throw Problem.timeout(line) }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        private func select(_ row: CPListItem) async throws {
            let handler = try XCTUnwrap(row.handler)
            await withCheckedContinuation { done in handler(row) { done.resume() } }
        }

        func testCarAndShortcutsShareThePhonePlayer() async throws {
            let environment = ProcessInfo.processInfo.environment
            guard let m = environment["KATER_AUDIO_MUSIC_PORT"].flatMap(UInt16.init),
                let b = environment["KATER_AUDIO_BOOK_PORT"].flatMap(UInt16.init)
            else { throw XCTSkip("Run scripts/check-mobile-audio.py with a disposable simulator.") }
            let session = MobileSession.shared
            await session.restore()
            let library = session.library
            let music = library.music
            let audio = library.listening
            guard library.restored, library.profiles == [.primary], library.ordered.isEmpty,
                music.accounts.connections.isEmpty, audio.connection == nil else { throw Problem.setup }
            let connection = try await music.accounts.save(service: .navidrome,
                address: "http://127.0.0.1:\(m)/travelaudio", credential: .password(username: "demo", password: "demo"))
            let client = try await Audiobookshelf.login(address: "http://127.0.0.1:\(b)", username: "Alex", password: "listen")
            try await audio.connect(client, catalogue: client.catalogue())
            let menu = CarMenu(library: library, playback: session.playback, video: false)
            defer { menu.disconnect() }
            func rows(_ menu: CarMenu) -> [CPListItem] {
                menu.sections(limit: 10, sectionLimit: 5).flatMap { $0.items.compactMap { $0 as? CPListItem } }
            }
            func item(_ title: String, _ menu: CarMenu) throws -> CPListItem {
                try XCTUnwrap(rows(menu).first(where: { $0.text == title }))
            }
            try await wait { rows(menu).contains(where: { $0.text == "After Hours" }) }
            XCTAssertNil(music.current)
            XCTAssertNil(audio.current)
            XCTAssertNil(session.playback.choice)
            XCTAssertTrue(menu.sections(limit: 0, sectionLimit: 2).isEmpty)
            let limited = menu.sections(limit: 3, sectionLimit: 1)
            XCTAssertEqual(limited.count, 1)
            XCTAssertLessThanOrEqual(limited.first?.items.count ?? 0, 3)
            XCTAssertFalse(rows(menu).contains { $0.text == "Empty collection" })
            let first = try item("After Hours", menu)
            if #available(iOS 26.4, *) { XCTAssertEqual(first.playbackConfiguration?.preferredPresentation, .audio) }
            try await select(first)
            try await wait { music.playing && music.elapsed > 0 }
            XCTAssertEqual(music.queue.order.map(\.track.id.value), ["t1-1", "t3-1", "t1-1", "t1-3"])
            let queue = music.queue.order.map(\.id)
            let pause = try item("Red Ferry", menu)
            XCTAssertTrue(pause.isPlaying)
            try await select(pause)
            XCTAssertFalse(music.playing)
            menu.disconnect()
            let reconnected = CarMenu(library: library, playback: session.playback, video: false)
            defer { reconnected.disconnect() }
            try await select(item("Red Ferry", reconnected))
            try await wait { music.playing }
            XCTAssertEqual(music.queue.order.map(\.id), queue)
            music.perform(.next)
            try await wait { music.current?.title == "Clear Sky" && music.playing }
            let title = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String
            XCTAssertEqual(title, "Clear Sky")

            let missing = PlayKaterAlbum()
            missing.album = "No exact match"
            do { _ = try await missing.perform(); XCTFail("Missing album played") } catch {}
            XCTAssertEqual(music.queue.order.map(\.id), queue)
            let action = try MobileAudioAction(library: library, playback: session.playback)
            let choices = try await action.resolve(.album, name: "Night Windows")
            XCTAssertEqual(choices.count, 2)
            XCTAssertEqual(Set(choices.map(\.description)).count, 2)
            XCTAssertEqual(music.queue.order.map(\.id), queue)
            let offline = try XCTUnwrap(URL(string: "http://127.0.0.1:\(m)/fixture/offline"))
            let online = try XCTUnwrap(URL(string: "http://127.0.0.1:\(m)/fixture/online"))
            _ = try await URLSession.shared.data(from: offline)
            do { try await action.play(choices[0]); XCTFail("An unavailable album replaced the queue") } catch {}
            XCTAssertEqual(music.queue.order.map(\.id), queue)
            let retryMenu = CarMenu(library: library, playback: session.playback, video: false)
            let retry = Languages.current.label("Try Again")
            try await wait { rows(retryMenu).contains(where: { $0.text == retry }) }
            _ = try await URLSession.shared.data(from: online)
            try await select(item(retry, retryMenu))
            try await wait { rows(retryMenu).contains(where: { $0.text == "After Hours" }) }
            retryMenu.disconnect()
            XCTAssertEqual(music.queue.order.map(\.id), queue)

            let album = PlayKaterAlbum()
            album.album = "  HARBOUR lights  "
            _ = try await album.perform()
            try await wait { music.playing && music.current?.title == "Red Ferry" }
            XCTAssertEqual(music.queue.order.count, 3)
            let playlist = PlayKaterPlaylist()
            playlist.playlist = "Harbour Lights"
            _ = try await playlist.perform()
            try await wait { music.playing && music.current?.title == "Dawn" }
            XCTAssertEqual(music.queue.order.count, 1)
            album.album = "Harbour Lights (Live in Oslo)"
            _ = try await album.perform()
            try await wait { music.playing && music.current?.title == "Red Ferry (Live)" }

            let book = try XCTUnwrap(audio.books.first(where: { $0.id == "ferry" }))
            audio.download(try await audio.downloadInfo(book))
            await audio.transfers[book.id]?.value
            XCTAssertTrue(audio.copy(for: book)?.finished == true)
            let disconnectBooks = try XCTUnwrap(URL(string: "http://127.0.0.1:\(b)/fixture/offline"))
            let reconnectBooks = try XCTUnwrap(URL(string: "http://127.0.0.1:\(b)/fixture/online"))
            _ = try await URLSession.shared.data(from: disconnectBooks)
            await audio.refresh(force: true)
            XCTAssertNotNil(audio.catalogueIssue)
            XCTAssertEqual(MobileAudioAction.books(audio).map(\.id), [book.id])
            let previous = music.queue.order.map(\.id)
            let resume = ResumeKaterBook()
            _ = try await resume.perform()
            try await wait { audio.playing && audio.session != nil }
            XCTAssertFalse(music.playing)
            XCTAssertEqual(music.queue.order.map(\.id), previous)
            XCTAssertEqual(audio.current?.title, "Die letzte Fähre")
            XCTAssertEqual(audio.position, 97, accuracy: 3)
            let chapter = try XCTUnwrap(audio.chapter)
            audio.seek(chapter.end + 1)
            try await wait { audio.chapter?.start != chapter.start && audio.playing }
            try await select(item("Die letzte Fähre", reconnected))
            XCTAssertFalse(audio.playing)
            let recorded = audio.position
            try await select(item("Die letzte Fähre", reconnected))
            try await wait { audio.playing }
            XCTAssertEqual(audio.position, recorded, accuracy: 2)
            _ = try await URLSession.shared.data(from: reconnectBooks)
            _ = try await playlist.perform()
            try await wait { !audio.playing && music.playing }

            // Select a verified offline copy by its exact revision. An access
            // denial is different from a transport failure.
            let reader = try XCTUnwrap(music.accounts.client)
            let lists = try await reader.playlists()
            let saved = try XCTUnwrap(lists.first(where: { $0.name == "After Hours" }))
            let tracks = try await reader.entries(in: saved.id).map(\.track)
            let group = try XCTUnwrap(MusicDownload.Selection(id: saved.id, name: saved.name, tracks: tracks))
            let downloads = music.accounts.downloads
            downloads.begin(group, music: music)
            try await wait { downloads.running == nil }
            XCTAssertTrue(downloads.issues.isEmpty)
            let savedRow = try item(saved.name, reconnected)
            let copies = MobileMusicCopy.available(in: music)
            XCTAssertEqual(copies.map(\.id), [saved.id])
            let denied = try XCTUnwrap(URL(string: "http://127.0.0.1:\(m)/fixture/denied"))
            _ = try await URLSession.shared.data(from: denied)
            playlist.playlist = saved.name
            let playing = music.queue.order.map(\.id)
            do { _ = try await playlist.perform(); XCTFail("Denied access used local fallback") } catch {}
            XCTAssertEqual(music.queue.order.map(\.id), playing)
            _ = try await URLSession.shared.data(from: offline)
            try await select(savedRow)
            try await wait { music.playing && music.current?.localCopy != nil }
            XCTAssertEqual(music.queue.order.map(\.track.id), tracks.map(\.id))
            let revisions = music.queue.order.map(\.track.localCopy)
            XCTAssertTrue(revisions.allSatisfy { $0 != nil })
            _ = try await playlist.perform()
            try await wait { music.playing && music.current?.localCopy != nil }
            XCTAssertEqual(music.queue.order.map(\.track.localCopy), revisions)
            _ = try await URLSession.shared.data(from: online)
            await downloads.remove(saved.id, from: music)
            XCTAssertTrue(MobileMusicCopy.available(in: music).isEmpty)
            try await select(savedRow)
            XCTAssertNil(music.current)
            playlist.playlist = "Harbour Lights"
            _ = try await playlist.perform()
            try await wait { music.playing }

            let stale = try item("After Hours", reconnected)
            let lookup = try MobileAudioAction(library: library, playback: session.playback)
            let result = try await lookup.resolve(.album, name: "Harbour Lights")
            try await music.accounts.remove(connection.id)
            music.accountsChanged()
            do { try await lookup.play(result[0]); XCTFail("A removed source played") } catch {}
            try await select(stale)
            XCTAssertNil(music.current)
            let oldBook = try item("Die letzte Fähre", reconnected)
            try await library.editProfile(existing: false, name: "Casey", currentPIN: "", pin: "1234")
            let locked = try XCTUnwrap(library.profiles.first(where: \.protected))
            try await library.switchProfile(to: locked, pin: "1234", playback: session.playback)
            XCTAssertTrue(rows(reconnected).isEmpty)
            try await select(oldBook)
            do { _ = try await resume.perform(); XCTFail("Private book played") } catch {}
            XCTAssertNil(library.listening.current)
        }
    }
#endif
