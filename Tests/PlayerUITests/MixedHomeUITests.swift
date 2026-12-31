// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// A dedicated simulator with scripts/music_fixture.py --personal --port 18957.
/// The local video, book and live station examples are for navigation only.
final class MixedHomeUITests: XCTestCase {
    @MainActor func testRememberGuide() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-language.interface", "en", "--lineup-fixture", "--live-tab"]
        app.launch()
        let open = app.buttons["guide.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        let later = app.buttons["guide.later"].firstMatch
        let earlier = app.buttons["guide.earlier"].firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        XCTAssertFalse(earlier.isEnabled)
        later.tap()
        XCTAssertTrue(earlier.isEnabled)
        app.buttons["guide.close"].firstMatch.tap()
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 6))
        app.buttons["Live TV"].firstMatch.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        XCTAssertTrue(earlier.isEnabled)
        app.buttons["guide.now"].firstMatch.tap()
        XCTAssertFalse(earlier.isEnabled)
    }

    @MainActor func testStartTab() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        let args = ["-AppleLanguages", "(de)", "-language.interface", "en", "--lineup-fixture"]
        app.launchArguments = args + ["-browse.openOn", "Listen"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 15))
        app.terminate()
        app.launchArguments = args + ["-browse.openOn", "Live TV"]
        app.launch()
        XCTAssertTrue(app.buttons["guide.open"].waitForExistence(timeout: 15))
        app.terminate()
        app.launchArguments = args + ["-browse.openOn", "lastUsed"]
        app.launch()
        XCTAssertTrue(app.buttons["guide.open"].waitForExistence(timeout: 15))
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 15))
    }

    @MainActor func testChooseStartPage() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-language.interface", "de", "--lineup-fixture"]
        app.launch()
        func choose(_ label: String) {
            let sources = app.buttons["browse.sources"].firstMatch
            XCTAssertTrue(sources.waitForExistence(timeout: 15))
            sources.tap()
            let settings = app.buttons["Startseite und Suche"].firstMatch
            for _ in 0..<4 where !settings.exists || !settings.isHittable { app.swipeUp() }
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            let pick = app.buttons["settings.openOn"].firstMatch
            XCTAssertTrue(pick.waitForExistence(timeout: 5))
            pick.tap()
            let start = app.buttons[label].firstMatch
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            start.tap()
            XCTAssertTrue(pick.waitForExistence(timeout: 5))
        }
        choose("Live-TV")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["guide.open"].waitForExistence(timeout: 15))
        choose("Startseite")
    }

    @MainActor func testEnglish() async throws { try await checkHome(de: false) }
    @MainActor func testGerman() async throws { try await checkHome(de: true) }

    @MainActor func testEmptyMusic() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        try await checkHome(de: true, empty: true)
    }

    @MainActor private func checkHome(de: Bool, empty: Bool = false) async throws {
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en",
                               "--lineup-fixture", "--mixed-home-fixture"]
        if empty { app.launchArguments.append("--empty-mixed-music") }
        app.launch()
        func snap(_ name: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let home = de ? "Startseite" : "Home"
        let watch = pad ? (de ? "Ansehen" : "Watch") : (de ? "Mediathek" : "Library")
        let listen = pad ? (de ? "Anhören" : "Listen") : (de ? "Musik" : "Music")
        let search = de ? "Suche" : "Search"
        let discover = de ? "Entdecken" : "Discover"
        func select(_ title: String) {
            let button = app.buttons[title].firstMatch
            if !button.exists && pad {
                let pages = title == home ? ["Previous Page", "Vorherige Seite"] : ["Next Page", "Nächste Seite"]
                for name in pages where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap() }
            }
            XCTAssertTrue(button.waitForExistence(timeout: 6), title)
            button.tap()
            sleep(1)
            snap(title)
        }
        let film = app.staticTexts["Blue Line"].firstMatch
        let book = app.buttons["home.continueListening"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 14))
        XCTAssertTrue(film.waitForExistence(timeout: 6))
        XCTAssertLessThan(film.frame.maxY, book.frame.minY)
        let albums = app.staticTexts[de ? "Zuletzt hinzugefügt" : "Recently Added"].firstMatch
        if empty {
            let upNext = app.staticTexts["Als Nächstes"].firstMatch
            XCTAssertTrue(upNext.waitForExistence(timeout: 8))
            XCTAssertFalse(albums.exists)
            XCTAssertLessThan(upNext.frame.minY - book.frame.maxY, 50)
            XCTAssertGreaterThan(upNext.frame.minY - book.frame.maxY, 18)
            let heading = app.staticTexts["Weiterhören"].firstMatch
            XCTAssertLessThan(heading.frame.minY - film.frame.maxY, 85)
        } else if !pad {
            XCTAssertTrue(albums.waitForExistence(timeout: 8))
            XCTAssertLessThan(book.frame.maxY, albums.frame.minY)
            XCTAssertFalse(app.buttons[discover].exists)
        }
        sleep(1)
        snap("Mixed")
        app.swipeUp()
        sleep(1)
        snap("Shelves")
        select(watch)
        if !pad {
            XCTAssertTrue(app.buttons[de ? "Hörbücher" : "Audiobooks"].firstMatch.exists)
            let header = app.navigationBars[watch].firstMatch.frame
            select(de ? "Live-TV" : "Live TV")
            let liveHeader = app.navigationBars[de ? "Live-TV" : "Live TV"].firstMatch.frame
            XCTAssertGreaterThan(header.height, 0)
            XCTAssertEqual(header.maxY, liveHeader.maxY, accuracy: 3)
            let guide = app.buttons["guide.open"].firstMatch
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
            guide.tap()
            let close = app.buttons["guide.close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 6))
            snap("Guide")
            close.tap()
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
        }
        select(listen)
        if empty {
            XCTAssertTrue(app.staticTexts["Hier erscheinen die Alben aus deiner Mediathek."].waitForExistence(timeout: 6))
            XCTAssertTrue(app.buttons["catalogue.explore"].exists)
            select(home)
            return
        }
        XCTAssertTrue(app.staticTexts["Harbour Lights (Live in Oslo)"].firstMatch.waitForExistence(timeout: 6))
        if !pad {
            app.staticTexts["Harbour Lights (Live in Oslo)"].firstMatch.tap()
            let play = app.buttons["music.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 8))
            select(watch)
            select(listen)
            XCTAssertTrue(play.waitForExistence(timeout: 6))
            XCTAssertTrue(app.staticTexts["Harbour Lights (Live in Oslo)"].firstMatch.exists)
            app.navigationBars.buttons.firstMatch.tap()
        }
        if pad { select(discover) }
        select(search)
        if !pad {
            for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                app.buttons[name].firstMatch.tap()
            }
            XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 6))
            XCTAssertTrue(app.segmentedControls["catalogue.scope"].exists)
            for name in ["Close", "Schließen"] where app.buttons[name].firstMatch.exists {
                app.buttons[name].firstMatch.tap()
            }
            XCTAssertTrue(app.buttons[listen].firstMatch.waitForExistence(timeout: 5))
            snap("Returned")
        }
        select(home)
        XCTAssertTrue(book.waitForExistence(timeout: 5))
    }

    @MainActor func testAdditionsGerman() async throws { try await additions(de: true) }
    @MainActor func testAdditionsEnglish() async throws { try await additions(de: false) }

    @MainActor private func additions(de: Bool) async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        let library = de ? "Mediathek" : "Library"
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en",
                               "--lineup-fixture", "--mixed-home-fixture", "--library-additions"]
        app.launch()

        func snap(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }
        func reveal(_ target: XCUIElement) {
            for _ in 0..<6 {
                if target.exists {
                    let frame = target.frame
                    if frame.minY < 106 { app.swipeDown(velocity: 360) }
                    else if frame.midY > app.frame.maxY - 112 { app.swipeUp(velocity: 360) }
                    else if target.isHittable { return }
                    else { app.swipeUp(velocity: 360) }
                } else { app.swipeUp(velocity: 360) }
            }
            snap("Unreachable")
            XCTFail("Could not reach collection or item")
        }

        let tab = app.buttons[library].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let groups = [
            ("movies", de ? "Neue Filme" : "New Movies", de ? "Alle Filme" : "All Movies",
             de ? "Filme" : "Movies", "Blue Line"),
            ("shows", de ? "Neue Serien" : "New TV Shows", de ? "Alle Serien" : "All TV Shows",
             de ? "Serien" : "TV Shows", "Northern Run"),
            ("books", de ? "Neue Hörbücher" : "New Audiobooks", de ? "Alle Hörbücher" : "All Audiobooks",
             de ? "Hörbücher" : "Audiobooks", "The Glass Ferry"),
        ]
        for (key, header, link, name, first) in groups {
            let button = app.buttons["library." + key].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 6))
            reveal(button)
            XCTAssertTrue(button.label.contains(link))
            let sectionTitle = app.staticTexts[header].firstMatch
            XCTAssertTrue(sectionTitle.exists)
            snap(key)
            XCTAssertFalse(button.frame.intersects(sectionTitle.frame), "\(sectionTitle.frame) / \(button.frame)")
            let previousPosition = button.frame.minY
            button.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 6))
            for _ in 0..<4 where !app.debugDescription.contains(first) { app.swipeUp() }
            XCTAssertTrue(app.debugDescription.contains(first))
            if key == "movies" {
                for _ in 0..<4 where !app.debugDescription.contains("Undated") { app.swipeUp() }
                XCTAssertTrue(app.debugDescription.contains("Undated"))
                XCTAssertFalse(app.debugDescription.contains("Northern Run"))
            }
            if key == "shows" { XCTAssertFalse(app.debugDescription.contains("Blue Line")) }
            snap(key + "All")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertEqual(button.frame.minY, previousPosition, accuracy: 10)

            let tile = key == "books"
                ? app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", first)).firstMatch
                : app.buttons.matching(NSPredicate(format: "label == %@", first)).firstMatch
            reveal(tile)
            tile.tap()
            sleep(1)
            snap(key + "Detail")
            XCTAssertFalse(app.buttons["library." + key].isHittable)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(button.waitForExistence(timeout: 6))
        }
        let downloads = app.buttons["library.downloads"].firstMatch
        reveal(downloads)
        snap("Utilities")
        XCTAssertGreaterThan(downloads.frame.midY, app.buttons["library.books"].frame.midY)
    }

    @MainActor func testLibraryRecovery() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        let args = ["-AppleLanguages", "(de)", "-language.interface", "en", "--lineup-fixture", "--mixed-home-fixture"]
        func snap(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }

        for empty in [true, false] {
            app.launchArguments = args + [empty ? "--empty-additions" : "--stale-additions"]
            app.launch()
            let tab = app.buttons["Library"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15))
            tab.tap()
            let movies = app.buttons["library.movies"]
            let shows = app.buttons["library.shows"]
            let books = app.buttons["library.books"]
            XCTAssertTrue(movies.waitForExistence(timeout: 6))
            XCTAssertLessThan(movies.frame.maxY, shows.frame.midY)
            XCTAssertLessThan(shows.frame.maxY, books.frame.midY)
            XCTAssertLessThan(books.frame.maxY, app.buttons["library.downloads"].frame.minY)
            XCTAssertFalse(app.staticTexts["New Movies"].exists)
            snap(empty ? "Empty" : "Stale")
            movies.tap()
            XCTAssertTrue(app.navigationBars["Movies"].waitForExistence(timeout: 6))
            XCTAssertEqual(app.debugDescription.contains("Blue Line"), !empty)
            snap(empty ? "EmptyFilms" : "CachedFilms")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(books.waitForExistence(timeout: 5))
            if !empty {
                let retry = app.buttons["Retry Studio"].firstMatch
                if !retry.isHittable { app.swipeUp(velocity: 360) }
                XCTAssertTrue(retry.isHittable)
                retry.tap()
                XCTAssertTrue(app.staticTexts["New Movies"].waitForExistence(timeout: 8))
                XCTAssertFalse(retry.exists)
                app.swipeDown()
                XCTAssertTrue(app.debugDescription.contains("Back on the Water"))
                snap("Recovered")
            }
            app.terminate()
        }
    }

    @MainActor func testMixedQueryGerman() async throws { try await search(de: true) }
    @MainActor func testMixedQueryEnglish() async throws { try await search(de: false) }

    @MainActor private func search(de: Bool) async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        let find = de ? "Suche" : "Search"
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en",
                               "--lineup-fixture", "--mixed-home-fixture", "--library-additions", "--mixed-artwork"]
        app.launch()
        func snap(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }
        let tab = app.buttons[find].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
            app.buttons[name].firstMatch.tap()
        }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        func enter(_ term: String) {
            field.tap()
            if field.buttons.firstMatch.exists && field.buttons.firstMatch.isHittable { field.buttons.firstMatch.tap() }
            field.typeText(term + "\n")
            sleep(2)
        }
        let films = app.staticTexts[de ? "Filme" : "Movies"].firstMatch
        let series = app.staticTexts[de ? "Serien" : "TV Shows"].firstMatch
        let books = app.staticTexts[de ? "Hörbücher" : "Audiobooks"].firstMatch
        let albums = app.staticTexts[de ? "Alben" : "Albums"].firstMatch
        let songs = app.staticTexts[de ? "Titel" : "Songs"].firstMatch
        let service = app.staticTexts["DroppedNeedle"].firstMatch
        enter("Harbour Lights")
        XCTAssertTrue(films.waitForExistence(timeout: 4))
        XCTAssertTrue(series.exists)
        XCTAssertFalse(service.exists)
        XCTAssertLessThan(films.frame.maxY, series.frame.minY)
        snap("AllMedia")
        let scope = app.buttons["search.scope"].firstMatch
        let reset = app.buttons["search.reset"].firstMatch
        scope.tap()
        let bookFilter = app.buttons[de ? "Hörbücher" : "Audiobooks"].firstMatch
        XCTAssertTrue(bookFilter.waitForExistence(timeout: 5))
        bookFilter.tap()
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertTrue(books.exists)
        XCTAssertFalse(films.exists)
        XCTAssertFalse(albums.exists)
        snap("Books")
        let jacket = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbour Lights")).firstMatch
        XCTAssertTrue(jacket.isHittable)
        jacket.tap()
        let chapter = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Departure")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 6))
        snap("BookDetail")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(reset.waitForExistence(timeout: 4))
        reset.tap()
        XCTAssertTrue(films.waitForExistence(timeout: 5))
        app.buttons["search.connection"].firstMatch.tap()
        let musicSource = app.buttons["DroppedNeedle"].firstMatch
        XCTAssertTrue(musicSource.waitForExistence(timeout: 5))
        musicSource.tap()
        XCTAssertTrue(albums.waitForExistence(timeout: 6))
        XCTAssertFalse(films.exists)
        snap("MusicSource")
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harbour Lights")).firstMatch
        XCTAssertTrue(album.isHittable)
        album.tap()
        XCTAssertTrue(app.buttons["music.play"].firstMatch.waitForExistence(timeout: 6))
        snap("AlbumDetail")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        XCTAssertTrue(films.waitForExistence(timeout: 5))
        let title = app.buttons.matching(NSPredicate(format: "label == %@", "Harbour Lights")).firstMatch
        XCTAssertTrue(title.exists)
        if title.isHittable {
            title.tap()
            sleep(1)
            snap("Film")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(films.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Harbour Lights")
        }
        app.swipeUp()
        sleep(1)
        snap("Lower")
        XCTAssertTrue(books.exists)
        XCTAssertTrue(albums.waitForExistence(timeout: 5))
        XCTAssertLessThan(books.frame.maxY, albums.frame.minY)
        app.swipeUp()
        sleep(1)
        snap("Songs")
        XCTAssertTrue(songs.waitForExistence(timeout: 5))
        XCTAssertLessThan(albums.frame.maxY, songs.frame.minY)
        if app.buttons["music.more.0"].isHittable {
            app.buttons["music.more.0"].swipeLeft(velocity: 400)
            sleep(1)
            snap("Scrolled")
            XCTAssertTrue(app.buttons["music.more.3"].isHittable)
        }
        enter("Blue Line")
        XCTAssertTrue(films.exists)
        for hidden in [series, books, albums, songs, service] { XCTAssertFalse(hidden.exists) }
        XCTAssertFalse(app.staticTexts[de ? "Keine Treffer" : "No results"].exists)
        snap("FilmOnly")
        enter("Unfindable Name")
        snap("Nothing")
        XCTAssertFalse(service.exists)
        for hidden in [films, series, books, albums, songs] { XCTAssertFalse(hidden.exists) }
        enter("Passage")
        snap("Partial")
        XCTAssertTrue(series.exists)
        XCTAssertFalse(app.staticTexts[de ? "Folgen" : "Episodes"].exists)
        let retry = app.buttons[de ? "Erneut versuchen" : "Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        if !retry.isHittable { app.swipeUp() }
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 6))
        XCTAssertTrue(series.exists)
        enter("Field 7")
        snap("Channels")
        XCTAssertTrue(app.staticTexts[de ? "Live-TV" : "Live TV"].exists)
        XCTAssertFalse(films.exists)
        enter("North")
        snap("North")
        XCTAssertTrue(scope.exists)
        scope.tap()
        let button = app.buttons[de ? "Filme" : "Movies"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        button.tap()
        sleep(1)
        snap("Filtered")
        XCTAssertFalse(series.exists)
        XCTAssertTrue(films.exists)
        app.buttons["search.reset"].firstMatch.tap()
        XCTAssertTrue(series.waitForExistence(timeout: 6))
        enter("Mara Vale")
        snap("MusicOnly")
        XCTAssertTrue(app.staticTexts[de ? "Interpreten" : "Artists"].firstMatch.exists)
        XCTAssertFalse(films.exists)
        XCTAssertFalse(series.exists)
        XCTAssertTrue(albums.exists)
        XCTAssertFalse(service.exists)
    }

    @MainActor func testPersonalHome() async throws { try await featured(de: true) }
    @MainActor func testShortHome() async throws { try await featured(de: false) }

    @MainActor private func featured(de: Bool) async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en",
                               "--lineup-fixture", "--mixed-home-fixture", "--library-additions", "--mixed-artwork",
                               "--empty-mixed-music", de ? "--personal-home" : "--short-home"]
        app.launch()
        func snap(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }

        let book = app.buttons["home.continueListening"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 18))
        let home = de ? "Startseite" : "Home"
        let heading = app.staticTexts[de ? "Für dich" : "New Movies"].firstMatch
        sleep(2)
        snap("Home")
        XCTAssertTrue(heading.waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts[de ? "Noch keine Alben" : "No albums yet"].exists)
        XCTAssertLessThan(book.frame.maxY, heading.frame.minY)
        XCTAssertLessThan(heading.frame.minY - book.frame.maxY, 48)
        let choices = app.buttons.matching(NSPredicate(format: "label == %@", "Desert Sky"))
        XCTAssertEqual(choices.count, 1)
        let card = choices.firstMatch
        if !card.isHittable || card.frame.maxY > app.frame.height - 85 { app.swipeUp(velocity: 400) }
        XCTAssertTrue(card.isHittable)
        let offset = card.frame.minY
        snap("Choice")
        card.tap()
        sleep(1)
        snap("Details")
        XCTAssertFalse(heading.isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars[home].waitForExistence(timeout: 5))
        XCTAssertEqual(card.frame.minY, offset, accuracy: 10)
        app.swipeUp()
        sleep(1)
        snap("Lower")
    }

    @MainActor func testHomeWithoutBookProgress() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-language.interface", "de", "--lineup-fixture",
                               "--mixed-home-fixture", "--library-additions", "--mixed-artwork", "--fresh-home"]
        app.launch()
        let shelf = app.buttons["home.books"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 18))
        let albums = app.staticTexts["Zuletzt hinzugefügt"].firstMatch
        XCTAssertTrue(albums.waitForExistence(timeout: 8))
        sleep(1)
        XCTAssertLessThan(shelf.frame.maxY, albums.frame.minY)
        XCTAssertFalse(app.buttons["home.continueListening"].exists)
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = "Fresh"
        item.lifetime = .keepAlways
        add(item)
        shelf.tap()
        XCTAssertTrue(app.navigationBars["Hörbücher"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(shelf.waitForExistence(timeout: 5))
    }
}
#endif
