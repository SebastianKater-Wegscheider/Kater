// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

struct LibraryBookmarkTests {
    let owner = UUID()
    let source = UUID()
    var film: Film {
        Film(id: source.uuidString + "/17", itemID: "17", title: "Harbour Lights", series: nil, seriesID: nil,
             episode: nil, overview: "", position: 0, duration: 7200, imageID: nil, year: 2025, played: false)
    }

    func recording(_ narrator: String) -> Audiobook {
        Audiobook(id: "17", title: "Harbour Lights", author: "Avery Lake", narrator: narrator, duration: 7200, hasCover: false)
    }

    @Test func profileAndEditionMustStillMatch() throws {
        let book = recording("Mara Vale")
        let audio = LibraryBookmark.book(book, library: source, profile: owner)
        let movie = LibraryBookmark.video(film, profile: owner)
        let saved = try audio.updating(movie.updating(Data(), saved: true), saved: true)
        let keys = LibraryBookmark.read(saved, profile: owner)
        #expect(keys == [audio, movie])
        #expect(LibraryBookmark.read(saved, profile: UUID()).isEmpty)
        #expect(saved.range(of: Data(book.title.utf8)) == nil)
        #expect(saved.range(of: Data("Mara Vale".utf8)) == nil)
        let visible = LibraryBookmark.resolve(keys, profile: owner, films: [film], books: [book], bookLibrary: source, channels: [])
        #expect(visible.count == 2)
        let replaced = LibraryBookmark.resolve(keys, profile: owner, films: [], books: [recording("Robin West")],
                                               bookLibrary: source, channels: [])
        #expect(replaced.isEmpty)
        let switched = LibraryBookmark.resolve(keys, profile: owner, films: [], books: [book], bookLibrary: UUID(), channels: [])
        #expect(switched.isEmpty)
        let remaining = try audio.updating(saved, saved: false)
        #expect(LibraryBookmark.read(remaining, profile: owner) == [movie])
        #expect(try movie.updating(remaining, saved: false).isEmpty)
    }

    @Test func stationAndProgrammeStayDistinct() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let show = Programme(title: "Night Pier", start: start, end: start.addingTimeInterval(3600))
        var channel = Channel(id: source.uuidString + "/17", name: "Field 1", group: "Live", guideID: "",
                              url: URL(string: "https://example.invalid/stream")!)
        let station = LibraryBookmark.station(channel, profile: owner)
        let slot = LibraryBookmark.station(channel, show: show, profile: owner)
        func matches(_ item: Channel) -> [LibraryBookmark: LibraryBookmark.Match] {
            LibraryBookmark.resolve([slot, station], profile: owner, films: [], books: [], bookLibrary: nil, channels: [item])
        }
        #expect(matches(channel).count == 1)
        channel.programmes = [show]
        #expect(matches(channel).count == 2)
        channel.programmes = [Programme(title: "Different programme", start: start, end: show.end)]
        #expect(matches(channel)[slot] == nil)
    }
}
