// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Testing

struct MusicCatalogueTests {
    private let fixture = """
    {"artists":[{"kind":"artist","title":"Mara Vale","place":"not_held","in_library":false}],
    "tracks":[
      {"kind":"track","title":"Red Ferry","artist":"Mara Vale","disambiguation":"Live",
       "musicbrainz_id":"d1099f9b-40c4-48ef-be96-5009874dd4eb","place":"not_held","requested":true,"in_library":false},
      {"kind":"track","title":"Red Ferry","artist":"Mara Vale","disambiguation":"Studio","place":"yours","in_library":true},
      {"kind":"track","title":"Unknown","artist":"Mara Vale","musicbrainz_id":"invalid","place":"not_held","in_library":false}],
    "albums":[{"kind":"album","title":"Harbour Lights","artist":"Mara Vale","place":"on_server","in_library":false,
       "musicbrainz_id":"d1099f9b-40c4-48ef-be96-5009874dd4eb"}],
    "track_status":"ok","artist_status":"timeout","album_status":"partial"}
    """
    private let now = Date(timeIntervalSince1970: 1234)
    private let context = CatalogueAccess.Context(library: LibraryScope(connectionID: UUID(), profileID: UUID()),
        account: UUID(), server: URL(string: "https://studio.example/music")!)

    @Test func favourOnlyMatchingKindsForSongsAndAlbums() throws {
        let song = try MusicCatalogue(data: Data(fixture.utf8), query: "Red Ferry")
        #expect(!song.artistsFirst && !song.albumsFirst)
        let album = try MusicCatalogue(data: Data(fixture.utf8), query: "  harbour   lights  ")
        #expect(album.albumsFirst && !album.artistsFirst)
        let artist = try MusicCatalogue(data: Data(fixture.utf8), query: "mára vale")
        #expect(artist.artistsFirst && !artist.albumsFirst)
        #expect(artist.artists.first?.identity == nil)
    }

    @Test func separatesMembershipIdentityAndPartialResponses() throws {
        let page = try MusicCatalogue(data: Data(fixture.utf8))
        #expect(page.incomplete)
        #expect(page.tracks.map(\.disambiguation) == ["Studio", "Live", nil])
        #expect(page.tracks.compactMap(\.candidate) == [.recording(id: "D1099F9B-40C4-48EF-BE96-5009874DD4EB")])
        #expect(page.albums.first?.candidate == nil)
        #expect(page.artists.first?.candidate == nil)
        let bad = fixture.replacingOccurrences(of: "\"kind\":\"track\"", with: "\"kind\":\"album\"")
        #expect(throws: Error.self) { try MusicCatalogue(data: Data(bad.utf8)) }
    }

    @Test func requiresExplicitUnexpiredConsentAndDiscardsLateAnswers() throws {
        var access = CatalogueAccess()
        let expires = now.addingTimeInterval(30)
        #expect(access.beginSearch(context, now: now) == nil)
        let old = access.begin(context, expires: expires)
        access.decide(old, context: context, now: now, approvedUntil: nil)
        #expect(access.phase == .denied)
        let active = access.begin(context, expires: expires)
        access.decide(old, context: context, now: now, approvedUntil: expires)
        #expect(access.phase == .pending)
        access.decide(active, context: context, now: now, approvedUntil: expires)
        let firstAttempt = access.beginSearch(context, now: now); let first = try #require(firstAttempt)
        let secondAttempt = access.beginSearch(context, now: now); let second = try #require(secondAttempt)
        let page = try MusicCatalogue(data: Data(fixture.utf8))
        access.receive(page, id: first, context: context, now: now)
        #expect(access.results == nil)
        access.receive(page, id: second, context: context, now: now)
        #expect(access.results != nil)
        #expect(access.beginSearch(context, now: expires) == nil)
        #expect(access.results == nil)
        #expect(access.phase == .expired)
    }

    @Test func changedPairingAndDisconnectInvalidateOutstandingSearch() throws {
        let expires = now.addingTimeInterval(30)
        for other in [
            CatalogueAccess.Context(library: context.library, account: context.account, server: context.server.appendingPathComponent("other")),
            .init(library: context.library, account: UUID(), server: context.server),
            .init(library: .init(connectionID: context.library.connectionID, profileID: UUID()), account: context.account, server: context.server)
        ] {
            var access = CatalogueAccess()
            let id = access.begin(context, expires: expires)
            access.decide(id, context: context, now: now, approvedUntil: expires)
            let pendingAttempt = access.beginSearch(context, now: now); let pending = try #require(pendingAttempt)
            #expect(access.beginSearch(other, now: now) == nil)
            access.receive(try MusicCatalogue(data: Data(fixture.utf8)), id: pending, context: context, now: now)
            #expect(access.results == nil)
            #expect(access.phase == .library)
            let again = access.begin(context, expires: expires)
            access.disconnect()
            access.decide(again, context: context, now: now, approvedUntil: expires)
            #expect(access.phase == .library)
        }
    }
}
