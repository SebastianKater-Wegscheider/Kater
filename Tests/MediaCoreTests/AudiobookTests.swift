// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

struct AudiobookTests {
    private let origin = URL(string: "https://library.example/abs")!

    @Test func downloadedEditionRequiresTheSameRecording() throws {
        let book = Audiobook(id: "harbour", title: "Harbour", author: "Lee", narrator: "Alex",
                             duration: 3600, hasCover: true)
        let data = """
            {"id":"harbour","media":{"audioFiles":[
              {"ino":"first","index":1,"duration":1800,"metadata":{"size":4,"ext":".mp3","mtimeMs":1}},
              {"ino":"last","index":2,"duration":1800,"metadata":{"size":6,"ext":".mp3","mtimeMs":2}}
            ],"chapters":[{"start":0,"end":1800,"title":"Port"},{"start":1800,"end":3600,"title":"Wake"}]}}
            """
        let copy = try BookDownload.plan(Data(data.utf8), book: book)
        let original = try JSONDecoder().decode(BookDownload.self, from: JSONEncoder().encode(copy))
        #expect(original.matches(book))
        #expect(original.savedBook.fileCount == 2)
        var updated = book
        updated.progress = ListeningPosition(seconds: 45, finished: false)
        #expect(original.matches(updated))
        let shorter = Audiobook(id: book.id, title: book.title, author: book.author, narrator: book.narrator,
                                duration: 1200, hasCover: true)
        #expect(!original.matches(shorter))
        let revised = Audiobook(id: book.id, title: book.title, author: book.author, narrator: "Kai",
                                duration: 3600, hasCover: true)
        #expect(!original.matches(revised))
        let page = """
            {"results":[{"id":"harbour","media":{"numAudioFiles":1,"duration":3600,
             "metadata":{"title":"Harbour","authorName":"Lee","narratorName":"Alex"}}}],"total":1}
            """
        let single = try #require(Audiobookshelf.decodePage(Data(page.utf8)).books.first)
        #expect(single.fileCount == 1)
        #expect(!original.matches(single))
        var point = ListeningCheckpoint(position: .init(seconds: 2400, finished: false),
                                        baseline: nil, duration: 3600, pending: true)
        point.fromDownload = true
        point.recording = original.savedBook.recording
        let restored = try JSONDecoder().decode(ListeningCheckpoint.self, from: JSONEncoder().encode(point))
        #expect(restored == point)
        for change in [("first", "new"), ("\"size\":4", "\"size\":5"), ("\"mtimeMs\":1", "\"mtimeMs\":3"),
                       ("\"index\":1", "\"index\":3")] {
            let payload = Data(data.replacingOccurrences(of: change.0, with: change.1).utf8)
            let other = try BookDownload.plan(payload, book: book).savedBook
            #expect(!original.matches(other))
            #expect(restored.downloadTarget(for: book.id, in: [other]) == nil)
            var later = restored
            later.recording = other.recording
            let accepted = later.acknowledgeDownload(restored, at: point.position, for: book.id, in: [original.savedBook])
            #expect(!accepted)
            #expect(later.pending)
        }
        updated.files = .unavailable
        #expect(!original.matches(updated))
        #expect(restored.downloadTarget(for: book.id, in: [updated]) == nil)
        let matching = try BookDownload.plan(Data(data.utf8), book: book).savedBook
        #expect(original.matches(matching))
        #expect(restored.downloadTarget(for: book.id, in: [matching]) == matching)
    }

    @Test func verifyingSavedRecordingsBoundsRequestsAndPreservesOrder() async throws {
        actor Requests {
            var seen = [String]()
            var active = 0
            var peak = 0
            func inspect(_ book: Audiobook, copies: [String: BookDownload]) async throws -> BookDownload {
                seen.append(book.id)
                active += 1
                peak = max(active, peak)
                defer { active -= 1 }
                try await Task.sleep(for: .milliseconds(book.id == "part0" ? 30 : 2))
                guard book.id != "part2", let copy = copies[book.id] else { throw PlaybackIssue.offline }
                return copy
            }
        }
        let requests = Requests()
        let books = (0..<11).map {
            Audiobook(id: "part\($0)", title: "Day \($0)", author: nil, narrator: nil, duration: 90, hasCover: false)
        }
        let copies = try Dictionary(uniqueKeysWithValues: books.dropLast().map { book in
            let data = """
                {"id":"\(book.id)","media":{"audioFiles":[
                  {"ino":"track","duration":90,"metadata":{"size":4,"ext":"mp3"}}]}}
                """
            return (book.id, try BookDownload.plan(Data(data.utf8), book: book))
        })
        let checked = try await Audiobookshelf.identifyDownloads(in: books, saved: copies, checkpoints: [:]) {
            try await requests.inspect($0, copies: copies)
        }
        #expect(checked.map(\.id) == books.map(\.id))
        #expect(await requests.peak <= 4)
        #expect(await requests.seen.sorted() == copies.keys.sorted())
        #expect(checked[2].needsFileCheck)
        #expect(copies["part2"]?.matches(checked[2]) == false)
        #expect(checked.last == books.last)
        #expect(checked[0] == copies["part0"]?.savedBook)

        var point = ListeningCheckpoint(position: .init(seconds: 45, finished: false), baseline: nil, duration: 90, pending: true)
        point.recording = copies["part0"]?.savedBook.recording
        let retained = try await Audiobookshelf.identifyDownloads(in: books, saved: [:], checkpoints: ["part0": point]) {
            try await requests.inspect($0, copies: copies)
        }
        #expect(retained[0] == checked[0])
        #expect(retained.dropFirst() == books.dropFirst())
        await #expect(throws: PlaybackIssue.rejected) {
            try await Audiobookshelf.identifyDownloads(in: books, saved: copies, checkpoints: [:]) { _ in
                throw PlaybackIssue.rejected
            }
        }
    }

    @Test func replacingAnEpisodeDoesNotAdvanceTheOldEdition() throws {
        var first = Audiobook(id: "one", title: "Pilot", author: nil, narrator: nil, duration: 3600, hasCover: false)
        var short = Audiobook(id: "one", title: "Pilot", author: nil, narrator: nil, duration: 1200, hasCover: false)
        var next = Audiobook(id: "two", title: "Return", author: nil, narrator: nil, duration: 1200, hasCover: false)
        let id = AudiobookSeries.ID(library: "library", series: "journey")
        first.series = .init(id: id, name: "Journey", sequence: "1")
        short.series = first.series
        next.series = .init(id: id, name: "Journey", sequence: "2")
        let group = try #require(AudiobookShelf(books: [short, next]).series.first)
        #expect(group.after(first) == nil)
        #expect(group.after(short) == next)
    }

    @Test func downloadedBookKeepsTrackOrderAndCrossFileChapter() async throws {
        let book = Audiobook(id: "harbour", title: "Harbour", author: nil, narrator: nil,
                             duration: 240, hasCover: false)
        let json = """
            {"id":"harbour","media":{"audioFiles":[
              {"ino":"last","index":2,"duration":120,"metadata":{"size":6,"ext":".mp3","mtimeMs":2}},
              {"ino":"first","index":1,"duration":120,"metadata":{"size":4,"ext":".mp3","mtimeMs":1}},
              {"ino":"skip","index":3,"isExcluded":true,"metadata":{"size":5,"ext":".mp3"}}
            ],"chapters":[{"start":90,"end":150,"title":"Night crossing"}]}}
            """
        var copy = try BookDownload.plan(Data(json.utf8), book: book)
        #expect(copy.parts.map(\.ino) == ["first", "last"])
        #expect(copy.bytes == 10)
        let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: copy.directory(root), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(count: 4).write(to: copy.file(root, index: 0))
        copy.verified = [Data(count: 32)]
        #expect(!copy.finished)
        #expect(throws: DownloadError.self) { try copy.session(root, progress: nil) }
        try Data(count: 6).write(to: copy.file(root, index: 1))
        copy.verified.append(Data(count: 32))
        let restored = try JSONDecoder().decode(BookDownload.self, from: JSONEncoder().encode(copy))
        let session = try restored.session(root, progress: ListeningPosition(seconds: 122, finished: false))
        #expect(session.track(at: 119) == 0)
        #expect(session.track(at: 120) == 1)
        #expect(session.chapter(at: 121)?.title == "Night crossing")
        #expect(session.progress?.resume == 122)
        try Data(count: 3).write(to: copy.file(root, index: 1))
        #expect(throws: DownloadError.self) { try restored.session(root, progress: nil) }
        for invalid in [json.replacingOccurrences(of: "last", with: "../unsafe"),
                        json.replacingOccurrences(of: "last", with: "first"),
                        json.replacingOccurrences(of: "harbour", with: "other")] {
            #expect(throws: PlaybackIssue.self) { try BookDownload.plan(Data(invalid.utf8), book: book) }
        }
    }

    @Test func singleFileDownloadWithoutChaptersDetectsChanges() throws {
        let book = Audiobook(id: "b", title: "Episode", author: nil, narrator: nil, duration: 600, hasCover: false)
        let json = """
            {"id":"b","media":{"audioFiles":[
              {"ino":"one","duration":600,"metadata":{"size":101,"ext":".M4B","mtimeMs":11}}
            ]}}
            """
        let plan = try BookDownload.plan(Data(json.utf8), book: book)
        #expect(plan.chapters.isEmpty && plan.parts.count == 1)
        let changed = json.replacingOccurrences(of: "11", with: "12")
        let updated = try BookDownload.plan(Data(changed.utf8), book: book)
        #expect(plan.parts != updated.parts)
    }

    @Test func continueListeningUsesTheLatestUnfinishedRecording() {
        func book(_ id: String, _ seconds: Double?, _ updated: Double, finished: Bool = false) -> Audiobook {
            Audiobook(id: id, title: "North Sea", author: nil, narrator: nil, duration: 600, hasCover: false,
                      progress: seconds.map {
                          ListeningPosition(seconds: $0, finished: finished, updated: Date(timeIntervalSince1970: updated))
                      })
        }
        let inactive = [book("new", nil, 5), book("reset", 0, 6), book("finished", 580, 7, finished: true),
                        book("end", 600, 8)]
        #expect(Audiobook.lastInProgress(in: inactive) == nil)
        let recent = book("rewound", 32, 4)
        let books = inactive + [recent, book("older", 402, 3)]
        #expect(Audiobook.lastInProgress(in: books) == recent)
    }

    @Test func filterItemsBeforeOfferingTheCollection() throws {
        let page = Data("""
            {"total":6,"results":[
             {"id":"a","media":{"metadata":{"title":"Fähre","authorName":"Ada","narratorName":"Sam"},"duration":600,"numAudioFiles":2}},
             {"id":"b","media":{"metadata":{"title":"Text"},"duration":10,"numAudioFiles":0}},
             {"id":"c","mediaType":"podcast","media":{"metadata":{"title":"News"},"duration":200}},
             {"id":"d","isMissing":true,"media":{"metadata":{"title":"Missing"},"duration":200}},
             {"id":"e","media":{"metadata":{},"duration":600}},
             {"id":"f","media":{"metadata":{"title":"No audio"}}}]}
            """.utf8)
        let result = try Audiobookshelf.decodePage(page)
        #expect(result.received == 6)
        #expect(result.total == 6)
        #expect(result.books.map(\.id) == ["a"])
        let book = try #require(result.books.first)
        #expect(book.matches("fähre"))
        #expect(book.matches("sam"))
        #expect(!book.hasCover)
    }

    @Test func additionsUseItemDatesAndSurviveTheCache() throws {
        let page = Data("""
            {"total":8,"results":[
             {"id":"a","addedAt":1690000000123,"media":{"metadata":{"title":"First"},"duration":600}},
             {"id":"b","addedAt":1700000000000,"media":{"metadata":{"title":"Later"},"duration":500}},
             {"id":"c","updatedAt":1700100000000,"media":{"metadata":{"title":"Old"},"duration":500}},
             {"id":"d","addedAt":null,"media":{"metadata":{"title":"Missing"},"duration":500}},
             {"id":"e","addedAt":"yesterday","media":{"metadata":{"title":"Unknown"},"duration":500}},
             {"id":"f","addedAt":0,"media":{"metadata":{"title":"Unset"},"duration":500}},
             {"id":"g","addedAt":9223372036854775807,"media":{"metadata":{"title":"Overflow"},"duration":500}},
             {"id":"h","isMissing":true,"addedAt":1800000000000,"media":{"metadata":{"title":"Gone"},"duration":500}}]}
            """.utf8)
        let books = try Audiobookshelf.decodePage(page).books
        #expect(books.count == 7)
        let cached = try JSONDecoder().decode([Audiobook].self, from: JSONEncoder().encode(books))
        #expect(cached == books)
        #expect(cached[0].addedAt == Date(timeIntervalSince1970: 1690000000.123))
        #expect(cached.dropFirst(2).allSatisfy { $0.addedAt == nil })
        #expect(AudiobookShelf(books: cached).recentlyAdded.map(\.id) == ["b", "a"])
        var old = try JSONDecoder().decode(Audiobook.self, from: Data(
            #"{"id":"a","title":"First","duration":600,"hasCover":false}"#.utf8))
        #expect(old.addedAt == nil)
        #expect(old.recording.matches(cached[0].recording))
        old.progress = ListeningPosition(seconds: 108, finished: false)
        #expect(Audiobook.lastInProgress(in: [cached[1], old])?.id == "a")
        #expect(AudiobookShelf(books: [old]).recentlyAdded.isEmpty)
    }

    @Test func newestBooksStayBoundedWithStableTies() {
        let books = (10...61).map { value -> Audiobook in
            var book = Audiobook(id: String(value), title: "North", author: nil, narrator: nil,
                                 duration: 930, hasCover: false)
            book.addedAt = Date(timeIntervalSince1970: Double(value / 2))
            return book
        }
        let newest = AudiobookShelf(books: books).recentlyAdded
        #expect(newest.count == 18)
        #expect(newest.prefix(4).map(\.id) == ["60", "61", "58", "59"])
        #expect(newest == AudiobookShelf(books: books.reversed()).recentlyAdded)
    }

    @Test func membershipIsScopedAndOldCataloguesRemainReadable() throws {
        let old = Data(#"{"id":"old","title":"A","duration":20,"hasCover":false}"#.utf8)
        #expect(try JSONDecoder().decode(Audiobook.self, from: old).series == nil)
        let page = Data("""
            {"total":6,"results":[
             {"id":"a","media":{"metadata":{"title":"First","series":[{"id":"k","name":"Sea","sequence":"2"}]},"duration":2}},
             {"id":"b","media":{"metadata":{"title":"Third","series":[{"id":"k","name":"Sea","sequence":10}]},"duration":50000}},
             {"id":"c","media":{"metadata":{"title":"Second","series":[{"id":"k","name":"Sea","sequence":"3"}]},"duration":40}},
             {"id":"d","media":{"metadata":{"title":"No number","series":[{"id":"k","name":"Sea"}]},"duration":60}},
             {"id":"e","media":{"metadata":{"title":"Sea – Folge 4","seriesName":"Sea #4"},"duration":8}},
             {"id":"f","media":{"metadata":{"title":"Book","series":false,"seriesName":2},"duration":60000}}]}
            """.utf8)
        let books = try Audiobookshelf.decodePage(page, library: "north").books
        var other = try #require(Audiobookshelf.decodePage(page, library: "south").books.first)
        other = Audiobook(id: "other", title: other.title, author: nil, narrator: nil,
                          duration: other.duration, hasCover: false, series: other.series)
        let shelf = AudiobookShelf(books: books + [other])
        #expect(shelf.singles.map(\.id) == ["e", "f"])
        #expect(shelf.series.map(\.episodes.count) == [4, 1])
        let first = try #require(shelf.series.first)
        #expect(first.episodes.map(\.id) == ["a", "c", "b", "d"])
        #expect(first.after(books[0])?.id == "c")
        #expect(first.after(books[2])?.id == "b")
        #expect(first.after(books[3]) == nil)
        var sameID = books[0]
        sameID.series = other.series
        #expect(first.after(sameID) == nil)
        #expect(first.after(other) == nil)
    }

    @Test func rejectExternalStreamsAndPreserveBasePaths() throws {
        for invalid in ["//outside.example/file.mp3", "https://outside.example/file.mp3",
                        "/s/../file.mp3", "/x/%2e%2e/file.mp3", "/file.mp3?token=private", "/file.mp3#fragment"] {
            #expect(throws: PlaybackIssue.self) { try Audiobookshelf.trackURL(invalid, server: origin) }
        }
        let one = try Audiobookshelf.trackURL("/s/item/One Two.m4b", server: origin)
        let two = try Audiobookshelf.trackURL("/abs/s/item/One%20Two.m4b", server: origin)
        #expect(one.absoluteString == "https://library.example/abs/s/item/One%20Two.m4b")
        #expect(one == two)
        #expect(throws: PlaybackIssue.self) { try Audiobookshelf.address("https://user:pw@example.org") }
    }

    @Test func chapterMetadataKeepsValidBookTimes() throws {
        let data = Data("""
            {"media":{"chapters":[
                {"start":0,"end":10.5,"title":"Dawn"},
                null,{"start":"broken"},{"start":8,"end":10},
                {"start":10.5,"end":20,"title":null},
                {"start":20,"end":20},{"start":20,"end":61},
                {"start":20,"end":60.1,"title":"Evening"},
                {"start":60.1,"end":60.2}
            ]}}
            """.utf8)
        let chapters = try Audiobookshelf.decodeChapters(data, duration: 60)
        #expect(chapters.map(\.start) == [0, 10.5, 20])
        #expect(chapters.map(\.title) == ["Dawn", nil, "Evening"])
        for empty in [#"{"media":{}}"#, #"{"media":{"chapters":null}}"#, #"{"media":{"chapters":false}}"#] {
            #expect(try Audiobookshelf.decodeChapters(Data(empty.utf8), duration: 60).isEmpty)
        }
    }

    @Test func independentChapterAndFileBoundaries() async throws {
        let access = Audiobookshelf.Access(connection: UUID(), server: origin, userID: "u", username: "A",
                                            token: "fiction", refresh: nil)
        let provider = Audiobookshelf(access)
        let body = """
            {"id":"session-1","playMethod":0,"startTime":12,"audioTracks":[
              {"startOffset":0,"duration":60,"contentUrl":"/s/item/a/1.mp3"},
              {"startOffset":60,"duration":40,"contentUrl":"/api/items/a/file/121","metadata":{"ext":".mp3"}}],
             "chapters":[{"start":0,"end":75,"title":"A"},{"start":72,"end":78},
                         {"start":75,"end":100,"title":"B"},{"start":100,"end":110}]}
            """
        let session = try await provider.decodeSession(Data(body.utf8), progress: nil)
        #expect(session.duration == 100)
        #expect(session.progress?.resume == 12)
        #expect(session.track(at: 59.9) == 0)
        #expect(session.track(at: 60) == 1)
        #expect(session.chapter(at: 60)?.title == "A")
        #expect(session.chapter(at: 75)?.title == "B")
        #expect(session.chapters.count == 2)
        #expect(session.chapter(at: 100) == nil)
        let gap = body.replacingOccurrences(of: "\"startOffset\":60", with: "\"startOffset\":70")
        await #expect(throws: PlaybackIssue.self) { try await provider.decodeSession(Data(gap.utf8), progress: nil) }
    }

    @Test func intentionalRewindsAndDivergentEdits() {
        let old = ListeningPosition(seconds: 140, finished: false)
        let here = ListeningPosition(seconds: 60, finished: false)
        let other = ListeningPosition(seconds: 190, finished: false)
        var entry = ListeningCheckpoint(position: here, baseline: old, duration: 600, pending: true)
        #expect(entry.choice(remote: nil, duration: 600) == .local)
        #expect(entry.choice(remote: old, duration: 600) == .local)
        #expect(entry.choice(remote: other, duration: 600) == .ask)
        #expect(entry.choice(remote: here, duration: 600) == .server)
        #expect(entry.choice(remote: other, duration: 830) == .server)
        entry.pending = false
        #expect(entry.choice(remote: other, duration: 600) == .server)
        #expect(entry.choice(remote: nil, duration: 600) == .local)
        #expect(ListeningPosition(seconds: 600, finished: true).resume == 0)
    }

    @Test func downloadedCheckpointRequiresTheCurrentEdition() throws {
        let id = "harbour"
        func recording(_ duration: Double) -> Audiobook {
            Audiobook(id: id, title: "Harbour", author: nil, narrator: nil, duration: duration, hasCover: false)
        }
        let old = ListeningPosition(seconds: 2600, finished: false)
        let rewind = ListeningPosition(seconds: 2400, finished: false)
        var saved = ListeningCheckpoint(position: rewind, baseline: old, duration: 3600, pending: true)
        saved.fromDownload = true
        var catalogue = [recording(3600)]
        #expect(saved.downloadTarget(for: id, in: catalogue) != nil)
        #expect(saved.downloadTarget(for: "missing", in: catalogue) == nil)

        // The catalogue can change while the provider looks up the current progress.
        catalogue = [recording(1200)]
        #expect(saved.downloadTarget(for: id, in: catalogue) == nil)
        #expect(saved.downloadTarget(for: id, in: [recording(7200)]) == nil)
        #expect(saved.pending && saved.position == rewind)
        for duration in [3598.0, 3602.0] {
            #expect(saved.downloadTarget(for: id, in: [recording(duration)]) == nil)
        }
        for duration in [3598.01, 3601.99] {
            let book = try #require(saved.downloadTarget(for: id, in: [recording(duration)]))
            #expect(saved.choice(remote: old, duration: book.duration) == .local)
            #expect(saved.choice(remote: rewind, duration: book.duration) == .server)
            #expect(saved.choice(remote: .init(seconds: 1900, finished: false), duration: book.duration) == .ask)
        }
        saved.pending = false
        #expect(saved.downloadTarget(for: id, in: [recording(3600)]) == nil)
        saved.pending = true
        saved.fromDownload = false
        #expect(saved.downloadTarget(for: id, in: [recording(3600)]) == nil)
    }

    @Test func downloadedReplyOnlyAcknowledgesTheOriginalCheckpoint() {
        let book = Audiobook(id: "harbour", title: "Harbour", author: nil, narrator: nil,
                             duration: 3600, hasCover: false)
        let old = ListeningPosition(seconds: 2600, finished: false)
        let sent = ListeningPosition(seconds: 2400, finished: false)
        var saved = ListeningCheckpoint(position: sent, baseline: old, duration: 3600, pending: true)
        saved.fromDownload = true
        var replaced = ListeningCheckpoint(position: sent, baseline: old, duration: 7200, pending: true)
        replaced.fromDownload = true
        var streamed = saved
        streamed.fromDownload = false
        var resolved = saved
        resolved.pending = false
        var edited = saved
        edited.baseline = nil
        for replacement in [replaced, streamed, resolved, edited] {
            #expect(replacement != saved)
            var current = replacement
            let accepted = current.acknowledgeDownload(saved, at: sent, for: book.id, in: [book])
            #expect(!accepted && current == replacement)
        }

        var missing = saved
        let removed = missing.acknowledgeDownload(saved, at: sent, for: book.id, in: [])
        #expect(!removed && missing == saved)
        var later = saved
        later.position = ListeningPosition(seconds: 370, finished: false)
        let advanced = later.acknowledgeDownload(saved, at: sent, for: book.id, in: [book])
        #expect(advanced && later.pending && later.position.seconds == 370)
        #expect(later.baseline == sent && later.choice(remote: sent, duration: 3600) == .local)
        var current = saved
        let confirmed = current.acknowledgeDownload(saved, at: sent, for: book.id, in: [book])
        #expect(confirmed && !current.pending && current.baseline == sent)
    }

    @Test func invalidDownloadedCheckpointsStayLocal() {
        func accepts(_ time: Double, saved: Double = 1, current: Double = 1) -> Bool {
            let book = Audiobook(id: "short", title: "Wave", author: nil, narrator: nil,
                                 duration: current, hasCover: false)
            var checkpoint = ListeningCheckpoint(position: .init(seconds: time, finished: time == saved),
                                                 baseline: nil, duration: saved, pending: true)
            checkpoint.fromDownload = true
            return checkpoint.downloadTarget(for: book.id, in: [book]) != nil
        }
        #expect(accepts(0))
        #expect(accepts(1))
        #expect(!accepts(1.1, saved: 1, current: 1.5))
        #expect(!accepts(1.1, saved: 1.5, current: 1))
        for invalid in [Double.nan, .infinity, -.infinity, -0.5] {
            #expect(!accepts(invalid))
            #expect(!accepts(0, saved: invalid))
            #expect(!accepts(0, current: invalid))
        }
        #expect(!accepts(0, saved: 0))
        #expect(!accepts(0, current: 0))
    }
}

#if os(macOS)
import AVFoundation

extension AudiobookTests {
    /// Start scripts/audiobookshelf-fixture.py --series on the Mac.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_AUDIOBOOK_SERIES"] == "1"))
    func seriesAcrossCataloguePages() async throws {
        let client = try await Audiobookshelf.login(address: "http://127.0.0.1:18796", username: "Alex", password: "listen")
        let catalogue = try await client.catalogue()
        let shelf = AudiobookShelf(books: catalogue)
        #expect(catalogue.count == 238)
        #expect(Set(catalogue.map(\.id)).count == 238)
        #expect(shelf.singles.count == 2)
        #expect(shelf.series.map(\.episodes.count).sorted() == [3, 4, 5, 7, 217])
        let group = try #require(shelf.series.first { $0.name == "Hafenfunk" })
        let episodes = group.episodes
        #expect(episodes.compactMap { $0.series?.sequence } == (1...218).filter { $0 != 211 }.map(String.init))
        let book = try #require(group.inProgress)
        #expect(book.id == "ferry_210")
        #expect(book.episodeTitle == "Wurzeln")
        let first = try await client.cover(episodes[0])
        let second = try await client.cover(episodes[1])
        let resume = try await client.cover(book)
        #expect(!first.isEmpty && !second.isEmpty && !resume.isEmpty)
        #expect(Set([first, second, resume]).count == 3)
        #expect(!episodes[4].hasCover)
        await #expect(throws: PlaybackIssue.self) { try await client.cover(episodes[4]) }
        #expect(catalogue.filter { $0.matches("wurzeln") } == [book])
        #expect(group.after(book)?.series?.sequence == "212")
        #expect(episodes.first?.progress?.finished == true)
        let session = try await client.open(book)
        #expect(session.tracks.count == 2)
        #expect(session.progress?.seconds == 97)
        try await client.report(session, position: 151, listened: 2, close: true)
        let refreshed = try await client.catalogue()
        #expect(refreshed.first { $0.id == book.id }?.progress?.seconds == 151)
        #expect(refreshed.first { $0.id == "ferry_212" }?.progress == nil)
        #expect(refreshed.first { $0.id == "ferry_1" }?.progress?.finished == true)
        await client.logout()
    }

    /// Start scripts/audiobookshelf-fixture.py --rotate on the Mac.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_AUDIOBOOK_FIXTURE"] == "1"))
    func localPlaybackRoundTrip() async throws {
        let client = try await Audiobookshelf.login(address: "http://127.0.0.1:18796", username: "Alex", password: "listen")
        let catalogue = try await client.catalogue()
        #expect(catalogue.count == 5)
        let book = try #require(catalogue.first { $0.id == "ferry" })
        if book.hasCover {
            let bytes = try await client.cover(book)
            #expect(bytes.count > 0)
        }
        let chapters = try await client.chapters(for: book)
        #expect(chapters.map(\.start) == [0, 90, 150])
        let otherBook = try #require(catalogue.first { $0.id != book.id })
        #expect(try await client.chapters(for: otherBook).isEmpty)
        let session = try await client.open(book)
        #expect(session.chapters == chapters)
        #expect(session.duration == 240)
        #expect(session.chapters.count == 3)
        #expect(session.track(at: 132) == 1)
        for index in session.tracks.indices {
            let stream = try await session.stream(track: index)
            let url = stream.url
            #expect(url.host() == "127.0.0.1")
            #expect(url.query == nil)
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            #expect(abs(duration - 120) < 0.1)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            #expect(tracks.count == 1)
            withExtendedLifetime(stream) {}
        }
        try await client.report(session, position: 132, listened: 2, close: false)
        try await client.report(session, position: 105, listened: 3, close: true)
        // A second device should see the rewind both on Home and when opening the recording.
        let other = try await Audiobookshelf.login(address: "http://127.0.0.1:18796", username: "Alex", password: "listen")
        let updated = try await other.catalogue()
        let resume = try #require(Audiobook.lastInProgress(in: updated))
        #expect(resume.id == book.id)
        #expect(resume.progress?.seconds == 105)
        let second = try await other.open(resume)
        #expect(second.progress?.seconds == 105)
        try await other.report(second, position: nil, listened: 0, close: true)
        await other.logout()
        let saved = try await client.catalogue().first { $0.id == "ferry" }
        #expect(saved?.progress?.seconds == 105)
        await client.logout()
    }

    /// Run separately from the token rotation test. Use --media on the loopback fixture.
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_AUDIOBOOK_MEDIA"] == "1"))
    func singleFileAndContinuousPlayback() async throws {
        func waitForEnd(_ queue: ListeningQueue) async throws -> ListeningQueue.Sample {
            for _ in 0..<150 {
                let sample = try queue.sample()
                if case .playing = sample { try await Task.sleep(for: .milliseconds(100)) }
                else { return sample }
            }
            return try queue.sample()
        }
        let client = try await Audiobookshelf.login(address: "http://127.0.0.1:18796", username: "Alex", password: "listen")
        let catalogue = try await client.catalogue()
        let single = try #require(catalogue.first { $0.id == "glass" })
        let original = try await client.open(single)
        #expect(original.tracks.count == 1)
        #expect(original.chapters.isEmpty)
        let queue = ListeningQueue(session: original)
        queue.player.isMuted = true
        defer { queue.stop() }
        try await queue.seek(to: 147, stoppingAt: nil)
        let asset = try #require(queue.player.currentItem?.asset as? AVURLAsset)
        let tagged = await original.readingChapters(from: asset.url)
        #expect(tagged.chapters.map(\.start) == [0, 90, 150])
        #expect(tagged.chapter(at: 101)?.title == "Nebelbank")
        #expect(tagged.chapter(at: 150)?.title == "Land in Sicht")
        let edited = try ListeningSession(id: original.id, tracks: original.tracks,
            chapters: [.init(start: 0, end: 240, title: "Server")], progress: nil)
        let preferred = await edited.readingChapters(from: asset.url)
        #expect(preferred.chapter(at: 101)?.title == "Server")
        queue.stopAt(150)
        queue.player.play()
        guard case .boundary(let at) = try await waitForEnd(queue) else {
            Issue.record("M4B timer ran past the chapter")
            return
        }
        #expect(at == 150)
        #expect(queue.player.rate == 0)
        queue.stopAt(nil)
        try await queue.seek(to: 180, stoppingAt: nil)
        #expect(abs(queue.player.currentTime().seconds - 180) < 0.1)
        queue.stop()
        try await client.report(tagged, position: 180, listened: 3, close: true)
        let reopened = try await client.open(single)
        #expect(reopened.progress?.resume == 180)
        try await client.report(reopened, position: nil, listened: 0, close: true)

        let split = try #require(catalogue.first { $0.id == "ferry" })
        let session = try await client.open(split)
        let multi = ListeningQueue(session: session)
        defer { multi.stop() }
        multi.player.isMuted = true
        try await multi.seek(to: 117, stoppingAt: nil)
        for _ in 0..<50 where multi.player.items().count < 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(multi.player.items().count == 2)
        multi.stopAt(120)
        #expect(multi.player.items().count == 1)
        multi.player.play()
        if case .boundary(let time) = try await waitForEnd(multi) {
            #expect(time == 120)
        } else { Issue.record("The timer must win at a file boundary") }
        try await multi.seek(to: 117, stoppingAt: 150)
        multi.player.defaultRate = 1.5
        multi.player.playImmediately(atRate: 1.5)
        // No polling at the cut. The queue must advance without a timer callback.
        let first = multi.player.currentItem
        for _ in 0..<150 {
            if multi.player.currentItem !== first { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(300))
        if case .playing(let time) = try multi.sample() {
            #expect(time > 120 && time < 123)
            #expect(multi.player.rate == 1.5)
        } else { Issue.record("Automatic transition missed the next file") }
        try await multi.seek(to: 116, stoppingAt: nil)
        try await multi.seek(to: 210, stoppingAt: nil)
        #expect(multi.player.items().count == 1)
        try await multi.seek(to: 239, stoppingAt: nil)
        multi.player.play()
        if case .finished = try await waitForEnd(multi) {} else { Issue.record("Missing end of book") }
        try await client.report(session, position: nil, listened: 0, close: true)
        await client.logout()
    }

}
#endif

#if os(macOS)
extension AudiobookTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
    func reconnectAfterReinstallOnlyWithoutLocalData() async throws {
        let profile = LegacyLibrary()
        defer { profile.cleanup() }
        let vault = Vault(service: profile.service)
        let old = Audiobookshelf.Access(connection: UUID(), server: origin, userID: "u", username: "Alex",
                                        token: "fiction", refresh: nil)
        let new = Audiobookshelf.Access(connection: UUID(), server: origin, userID: "v", username: "Kim",
                                        token: "new", refresh: nil)
        try await vault.connectListening(old, books: [], replacing: nil)
        await #expect(throws: PlaybackIssue.self) {
            try await vault.connectListening(new, books: [], replacing: nil)
        }
        let point = ListeningCheckpoint(position: .init(seconds: 90, finished: false), baseline: nil,
                                        duration: 3600, pending: true)
        try await vault.saveCheckpoints(["book": point], connection: old.connection)
        try FileManager.default.removeItem(at: profile.directory.appending(component: "listening-\(old.connection)-books"))
        await #expect(throws: PlaybackIssue.self) {
            try await vault.connectListening(new, books: [], replacing: nil)
        }
        #expect(try await vault.listeningState(includeBooks: false)?.checkpoints["book"]?.pending == true)
        try FileManager.default.removeItem(at: profile.directory)
        let reinstalled = Vault(service: profile.service)
        try await reinstalled.connectListening(new, books: [], replacing: nil)
        #expect(try await reinstalled.listeningState(includeBooks: true)?.connection == new.connection)
        await #expect(throws: PlaybackIssue.self) {
            try await reinstalled.saveCheckpoints(["book": point], connection: old.connection)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
    func encryptedPerProfileAndRemoved() async throws {
        let first = LegacyLibrary(), second = LegacyLibrary()
        defer { first.cleanup(); second.cleanup() }
        let vault = Vault(service: first.service)
        let id = UUID()
        let access = Audiobookshelf.Access(connection: id, server: origin, userID: "u", username: "Alex",
                                           token: "fiction", refresh: nil)
        let client = Audiobookshelf(access)
        let book = Audiobook(id: "recording", title: "Test Recording", author: nil, narrator: nil,
                             duration: 3600, hasCover: false,
                             series: .init(id: .init(library: "library", series: "one"), name: "Test Series", sequence: "10"))
        _ = try await client.save(in: vault, books: [book])
        let point = ListeningCheckpoint(position: .init(seconds: 128, finished: false), baseline: nil,
                                        duration: 3600, pending: true)
        try await vault.saveCheckpoints([book.id: point], connection: id)
        #expect(try await vault.connectionIDs().isEmpty)
        #expect(try await Vault(service: second.service).listeningState(includeBooks: true) == nil)
        let restored = try await Vault(service: first.service).listeningState(includeBooks: true)
        #expect(restored?.books == [book])
        #expect(restored?.checkpoints[book.id]?.position.seconds == 128)
        let hidden = try await vault.listeningState(includeBooks: false)
        #expect(hidden?.books.isEmpty == true)
        for file in try FileManager.default.contentsOfDirectory(at: first.directory, includingPropertiesForKeys: nil) {
            let bytes = try Data(contentsOf: file)
            #expect(bytes.range(of: Data(book.title.utf8)) == nil)
            #expect(bytes.range(of: Data(book.id.utf8)) == nil)
        }
        let other = Vault(service: second.service)
        let secondID = UUID()
        let otherAccess = Audiobookshelf.Access(connection: secondID, server: origin, userID: "v", username: "Kim",
                                               token: "second", refresh: nil)
        try await other.connectListening(otherAccess, books: [book], replacing: nil)
        let part = BookDownload.Part(ino: "track", ext: "mp3", bytes: 4, modified: nil, duration: book.duration)
        let firstCopy = BookDownload(id: UUID(), book: book, chapters: [], parts: [part], verified: [Data(count: 32)])
        let secondCopy = BookDownload(id: UUID(), book: book, chapters: [], parts: [part])
        let root = try await vault.listeningDirectory(id)
        try FileManager.default.createDirectory(at: firstCopy.directory(root), withIntermediateDirectories: true)
        let file = firstCopy.file(root, index: 0)
        try Data(count: 4).write(to: file)
        async let saveFirst: Void = vault.saveBookDownload(firstCopy, connection: id)
        async let saveSecond: Void = other.saveBookDownload(secondCopy, connection: secondID)
        _ = try await (saveFirst, saveSecond)
        #expect(try await vault.bookDownloads(id)[book.id]?.finished == true)
        #expect(try await other.bookDownloads(secondID)[book.id]?.finished == false)
        await #expect(throws: PlaybackIssue.self) { try await other.bookDownloads(id) }
        try Data(count: 3).write(to: file)
        #expect(try await vault.bookDownloads(id)[book.id]?.finished == false)
        try await vault.disconnectListening(id)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try await other.bookDownloads(secondID)[book.id]?.id == secondCopy.id)
        try await other.disconnectListening(secondID)
        #expect(try await vault.listeningState(includeBooks: true) == nil)
        await #expect(throws: PlaybackIssue.self) {
            try await vault.saveCheckpoints([book.id: point], connection: id)
        }
    }
}
#endif
