// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

struct MusicMatchesTests {
    private let profile = UUID()
    private let trackID = UUID()
    private let releaseID = UUID()
    private func makeSource() -> LibraryScope { LibraryScope(connectionID: UUID(), profileID: profile) }
    private func page(_ scope: LibraryScope, title: String = "Red Ferry", album: String = "Harbour Lights",
                      otherRelease: Bool = false, missing: Bool = false, seconds: Int = 206,
                      year: Int = 2011) -> MusicResults {
        let local = MusicID(scope: scope, kind: .album, value: "7")
        let edition = MusicAlbum(id: local, name: album, year: year, releaseID: otherRelease ? UUID() : releaseID)
        let song = MusicTrack(id: MusicID(scope: scope, kind: .track, value: "7"), title: title,
                              artist: "Mara Vale", album: local, disc: 1, number: 2, seconds: seconds,
                              musicBrainzID: missing ? nil : trackID)
        return MusicResults(artists: [], albums: [edition], tracks: [song])
    }

    @Test func oneStableRowSelectsExactlyOneSource() throws {
        let a = makeSource(), b = makeSource()
        var results = MusicMatches(profile: profile)
        let one = results.begin(a)
        let two = results.begin(b)
        results.finish(try #require(two), with: page(b))
        let initial = try #require(results.rows().first)
        results.finish(try #require(one), with: page(a))
        let rows = results.rows(preferred: b)
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(row.id == initial.id)
        #expect(row.selected.id.scope == b)
        #expect(row.alternatives.map(\.id.scope) == [a])
        let explicit = results.rows(preferred: a, selection: row.selected.id)
        #expect(explicit.first?.selected.id.scope == b)
        #expect(results.rows(preferred: a).first?.selected.id.scope == a)
        let left = try OpenSubsonic(scope: a, root: URL(string: "https://one.example/subsonic")!) { _ in throw CancellationError() }
        let right = try OpenSubsonic(scope: b, root: URL(string: "https://two.example")!) { _ in throw CancellationError() }
        #expect(try right.streamRequest(row.selected.id).url?.host() == "two.example")
        #expect(throws: MusicLibraryError.invalidRequest) { try left.streamRequest(row.selected.id) }
    }

    @Test func conflictingOrInsufficientEvidenceKeepsCopiesSeparate() throws {
        let a = makeSource(), b = makeSource()
        let same = page(b)
        for candidate in [
            page(b, title: "Red Ferry (Live)"), page(b, album: "Harbour Lights (Remastered)"),
            page(b, otherRelease: true), page(b, missing: true), page(b, seconds: 208),
            page(b, album: "Winter compilation"), page(b, year: 2026),
            MusicResults(artists: [], albums: [], tracks: same.tracks),
            MusicResults(artists: [], albums: same.albums + same.albums, tracks: same.tracks)
        ] {
            var results = MusicMatches(profile: profile)
            let one = results.begin(a), two = results.begin(b)
            results.finish(try #require(one), with: page(a))
            results.finish(try #require(two), with: candidate)
            #expect(results.rows().map(\.selected.id.scope) == [a, b])
        }
    }

    @Test func staleResponsesAndForeignProfilesNeverResurrectRows() throws {
        let a = makeSource(), b = makeSource()
        var results = MusicMatches(profile: profile)
        let other = LibraryScope(connectionID: a.connectionID, profileID: UUID())
        let rejected = results.begin(other)
        #expect(rejected == nil)
        let old = results.begin(a), fresh = results.begin(a), two = results.begin(b)
        results.finish(try #require(fresh), with: page(a))
        results.finish(try #require(old), with: page(a, title: "old"))
        results.finish(try #require(two), with: page(b))
        let outage = results.begin(b)
        results.finish(try #require(outage), with: nil)
        #expect(results.rows(preferred: b).first?.selected.title == "Red Ferry")
        #expect(results.rows(preferred: b).first?.selected.id.scope == a)
        let late = results.begin(a)
        results.remove(a)
        let reload = results.begin(a)
        results.finish(try #require(late), with: page(a))
        #expect(results.rows().isEmpty)
        results.finish(try #require(reload), with: page(other))
        #expect(results.rows().isEmpty)
    }

    @Test func doNotUseAnUntypedAlbumOrArtistIDAsATrack() async throws {
        let source = makeSource()
        let id = trackID.uuidString
        let reader = try OpenSubsonic(scope: source, root: URL(string: "https://one.example")!) { _ in
            let data = """
            {"subsonic-response":{"status":"ok","version":"1.16.1","searchResult3":{"song":[
              {"id":"1","title":"A","mediaType":"song","musicBrainzId":"\(id)"},
              {"id":"2","title":"B","mediaType":"album","musicBrainzId":"\(id)"},
              {"id":"3","title":"C","musicBrainzId":"\(id)"}
            ]}}}
            """
            return .init(status: 200, data: Data(data.utf8))
        }
        let songs = try await reader.search("Ferry", offset: 0, limit: 3).tracks
        #expect(songs.map(\.musicBrainzID) == [trackID, nil, nil])
    }

    private actor Reads {
        var count = 0
        func record() { count += 1 }
    }

    private func reader(_ source: LibraryScope, duration: Int = 206, denied: Bool = false, reads: Reads? = nil) throws -> OpenSubsonic {
        let song = #"{"id":"7","albumId":"7","title":"Red Ferry","artist":"Mara Vale","discNumber":1,"track":2,"duration":\#(duration),"mediaType":"song","musicBrainzId":"\#(trackID)"}"#
        let album = #"{"id":"7","name":"Harbour Lights","year":2011,"musicBrainzId":"\#(releaseID)","song":[\#(song)]}"#
        return try OpenSubsonic(scope: source, root: URL(string: "https://music.example")!) { request in
            #expect(request.url?.lastPathComponent == "getAlbum.view")
            await reads?.record()
            if denied { return .init(status: 403, data: Data()) }
            let json = #"{"subsonic-response":{"status":"ok","version":"1.16.1","album":\#(album)}}"#
            return .init(status: 200, data: Data(json.utf8))
        }
    }

    @Test func repeatedSearchSharesEditionButRechecksEachTrack() async throws {
        let scope = makeSource()
        let reads = Reads()
        let client = try reader(scope, reads: reads)
        let id = try #require(page(scope).albums.first?.id)
        let original = page(scope).tracks
        let different = page(scope, seconds: 211).tracks
        let first = try await client.edition(id, containing: original)
        #expect(first?.releaseID == releaseID)
        #expect(try await client.edition(id, containing: different) == nil)
        #expect(await reads.count == 1)
        let another = try reader(scope, reads: reads)
        #expect(try await another.edition(id, containing: original)?.releaseID == releaseID)
        #expect(await reads.count == 2)
    }

    @Test func searchFetchesMissingEditionContextAndKeepsTheChosenProvider() async throws {
        let a = makeSource(), b = makeSource()
        let hitA = MusicResults(artists: [], albums: [], tracks: page(a).tracks)
        let hitB = MusicResults(artists: [], albums: [], tracks: page(b).tracks)
        let (index, issues) = try await MusicMatches.resolve([(reader(a), hitA), (reader(b), hitB)], profile: profile)
        #expect(issues.isEmpty)
        let rows = index.rows(preferred: a)
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        let copy = try #require(row.alternatives.first)
        #expect(copy.id.scope == b)
        let switched = index.rows(preferred: a, choices: [row.id: copy.id])
        #expect(switched.first?.id == row.id)
        #expect(switched.first?.selected.id == copy.id)
        #expect(switched.first?.alternatives.map(\.id) == [row.selected.id])
    }

    @Test func outdatedDetailsAndLostPermissionCannotCreateACopy() async throws {
        let a = makeSource(), b = makeSource()
        let missing = MusicResults(artists: [], albums: [], tracks: page(b).tracks)
        let mismatch = try await MusicMatches.resolve([(reader(a), page(a)), (reader(b, duration: 200), missing)], profile: profile)
        #expect(mismatch.matches.rows().count == 2)
        let denied = try await MusicMatches.resolve([(reader(a), page(a)), (reader(b, denied: true), missing)], profile: profile)
        #expect(denied.issues[b] == .forbidden)
        #expect(denied.matches.rows().map(\.selected.id.scope) == [a])
        let unknown = try await MusicMatches.resolve([(reader(a, denied: true), page(a)), (reader(b), missing)], profile: UUID())
        #expect(unknown.matches.rows().isEmpty)
        #expect(unknown.issues.isEmpty)
    }
}
