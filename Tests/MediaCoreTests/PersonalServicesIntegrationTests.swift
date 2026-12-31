// SPDX-License-Identifier: MPL-2.0
#if os(macOS) && DEBUG
    import Foundation
    import Testing
    @testable import MediaCore

    /// Run scripts/request_fixture.py --port 19809 --status-delay 2 --index-delay 3 on a fresh instance.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_SERVICE_FIXTURES"] == "1"))
    func personalServicesThroughPlayback() async throws {
        let base = "http://127.0.0.1:19809"
        let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/fixture/ready")!)
        let ready = try JSONDecoder().decode([String: String].self, from: data)
        try #require(ready["fixture"] == "Kater fictional requests")
        let store = LegacyLibrary()
        defer { store.cleanup() }
        let profile = UUID()
        let vault = Vault(service: store.service)
        let seed = try Account(source: .jellyfin, address: base + "/jellyfin", username: "demo", secret: "demo")
        let account = try await Jellyfin(seed).login()
        let jelly = Jellyfin(account)
        let shelf = try await jelly.library()
        #expect(shelf.films.count == 3)
        try await vault.save(account, shelf: shelf)
        let abs = try await Audiobookshelf.login(address: base + "/books", username: "demo", password: "demo")
        let books = try await abs.catalogue()
        #expect(books.count == 1 && books[0].progress?.seconds == 42)
        let accountID = try await abs.save(in: vault, books: books)
        let seerr = try await PersonalCatalogue.signIn(
            service: .seerr, address: base + "/seerr", username: "demo@example.invalid", secret: "demo",
            profile: profile, library: account.id)
        let rmab = try await PersonalCatalogue.signIn(
            service: .books, address: base + "/rmab", username: "", secret: "rmab_demo", profile: profile,
            library: accountID)
        do {
            try await vault.saveRequestLogin(seerr, replacing: nil, profile: profile)
            try await vault.saveRequestLogin(rmab, replacing: nil, profile: profile)
            try await exercisePairedServices(vault, profile, jelly, shelf, abs, seerr, rmab)
        } catch {
            try? await vault.disconnectRequests(seerr.pair)
            try? await vault.disconnectRequests(rmab.pair)
            try? await vault.remove(connection: account.id)
            try? await vault.disconnectListening(accountID)
            throw error
        }
        try await vault.disconnectRequests(seerr.pair)
        try await vault.disconnectRequests(rmab.pair)
        try await vault.remove(connection: account.id)
        try await vault.disconnectListening(accountID)
    }

    private func exercisePairedServices(
        _ vault: Vault, _ profile: UUID, _ jelly: Jellyfin, _ shelf: Shelf, _ abs: Audiobookshelf,
        _ seerr: PersonalCatalogue.SignIn, _ rmab: PersonalCatalogue.SignIn
    ) async throws {
        let video = try await vault.requestCatalogue(seerr.pair, profile: profile)
        let audio = try await vault.requestCatalogue(rmab.pair, profile: profile)
        let series = try await video.search("Night Pier")
        let films = try await video.search("Cloud Deck")
        let editions = try await audio.search("Glass Ferry")
        let tv = try await video.detail(#require(series.first))
        let movie = try await video.detail(#require(films.first))
        let book = try #require(editions.first)
        #expect(book.narrator == "Mara Vale")
        #expect(movie.year == "2025")
        let rows = RequestAvailability.video(tv, visible: shelf.films, metadata: shelf.metadata ?? [:])
        #expect(tv.seasons.map(\.held) == [true, false, true])
        #expect(
            tv.seasons.map { RequestAvailability.access($0, in: rows) } == [
                .playable(resumable: false), .missing, .partial,
            ])
        let cancel = try await video.review(tv, seasons: [2])
        await video.cancel(cancel)
        #expect(try await video.history().isEmpty)
        let order = try await video.submit(video.review(tv, seasons: [2]))
        let feature = try await video.submit(video.review(movie))
        let recording = try await audio.submit(audio.review(book))
        #expect(order.seasons == [2] && order.state == .pending)
        #expect(feature.state == .pending && recording.state == .pending)
        try await Task.sleep(for: .milliseconds(2200))
        let orders = try await video.history()
        let reading = try await audio.refreshed(recording)
        #expect(orders.count == 2 && orders.allSatisfy { $0.state == .complete })
        #expect(reading.state == .complete)
        #expect(try await jelly.library().films.count == 3)
        #expect(try await abs.catalogue().count == 1)
        try await Task.sleep(for: .seconds(3))
        let library = try await jelly.library()
        let all = RequestAvailability.video(tv, visible: library.films, metadata: library.metadata ?? [:])
        let movies = RequestAvailability.video(movie, visible: library.films, metadata: library.metadata ?? [:])
        #expect(all.count == 5 && movies.count == 1)
        for film in [try #require(all.first { $0.seasonNumber == 2 }), try #require(movies.first)] {
            let start = try await jelly.watchState(film.itemID)
            #expect(start.seconds == 0 && start.PlayCount == 0)
            let ticket = try await jelly.prepare(film)
            #expect(ticket.direct)
            var request = URLRequest(url: ticket.url)
            request.setValue("bytes=0-31", forHTTPHeaderField: "Range")
            try #require(ticket.url.host() == "127.0.0.1" && ticket.url.port == 19809)
            let bytes = try await URLSession.shared.data(for: request)
            #expect(bytes.0.count == 32)
            try await jelly.report(.play, ticket: ticket, seconds: 0, paused: false)
            try await jelly.report(.stop, ticket: ticket, seconds: 18, paused: true)
            let stopped = try await jelly.watchState(film.itemID)
            #expect(stopped.seconds == 18 && stopped.PlayCount == 1)
        }
        let books = try await abs.catalogue()
        let matched = RequestAvailability.recordings(book, delivered: reading.libraryAsin, books: books)
        #expect(matched.exact.count == 1)
        let item = try #require(matched.exact.first)
        let session = try await abs.open(item)
        let bytes = try await session.tracks[0].file.read("", from: 0, count: 32)
        #expect(bytes.count == 32)
        try await abs.report(session, position: 15, listened: 15, close: true)
        let refreshed = try await abs.catalogue()
        #expect(refreshed.map { $0.progress?.seconds } == [42, 15])
    }
#endif
