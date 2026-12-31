// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation
import Testing
@testable import MediaCore

struct MusicLyricsTests {
    private static let scope = LibraryScope(connectionID: UUID(), profileID: UUID())

    private func queue() -> MusicQueue {
        let track = MusicTrack(id: MusicID(scope: Self.scope, kind: .track, value: "song+1"), title: "Timetable",
                               album: .init(scope: Self.scope, kind: .album, value: "first"), seconds: 90)
        let other = MusicTrack(id: MusicID(scope: Self.scope, kind: .track, value: "song+2"), title: "Timetable",
                               album: .init(scope: Self.scope, kind: .album, value: "live"))
        var queue = MusicQueue()
        queue.start([track, track, other], at: 0)
        return queue
    }

    private func reader(supported: Bool = true, body: String, path: String = "/subsonic") throws -> OpenSubsonic {
        try OpenSubsonic(scope: Self.scope, root: URL(string: "https://music.example" + path)!) { input in
            let url = try #require(input.url)
            let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(input.httpMethod == "GET")
            #expect(url.host == "music.example")
            let payload: String
            if url.path == path + "/rest/getOpenSubsonicExtensions.view" {
                payload = supported ? #""openSubsonicExtensions":[{"name":"songLyrics","versions":[1,2]}]"#
                                    : #""openSubsonicExtensions":[{"name":"songLyrics","versions":[7]}]"#
            } else {
                #expect(supported && url.path == path + "/rest/getLyricsBySongId.view")
                #expect(fields.first { $0.name == "id" }?.value == "song+1")
                #expect(Set(fields.map(\.name)) == ["id", "c", "v", "f"])
                payload = #""lyricsList":{"structuredLyrics":\#(body)}"#
            }
            return .init(status: 200, data: Data(#"{"subsonic-response":{"status":"ok",\#(payload)}}"#.utf8))
        }
    }

    @Test func noReadWithoutPermissionForTheExactOccurrenceAndClient() async throws {
        let client = try OpenSubsonic(scope: Self.scope, root: URL(string: "https://music.example")!) { _ in
            Issue.record("No library operation was authorised")
            throw CancellationError()
        }
        let entries = queue().order
        let first = entries[0]
        let permission = MusicLyrics.Approval(confirmingOwnTextFor: first, on: client)
        #expect(try await client.lyrics(for: first, approval: nil) == nil)
        for other in entries.dropFirst() {
            #expect(try await client.lyrics(for: other, approval: permission) == nil)
        }
        let renewed = try reader(body: "[]")
        let foreign = MusicLyrics.Approval(confirmingOwnTextFor: first, on: renewed)
        #expect(try await client.lyrics(for: first, approval: foreign) == nil)
    }

    @Test func unsupportedAndBlankLeaveNoText() async throws {
        let first = queue().order[0]
        for client in [try reader(supported: false, body: "[]"), try reader(body: "[]"),
                       try reader(body: #"[{"line":[{"value":"  "},{"value":"\n"}]}]"#)] {
            let approval = MusicLyrics.Approval(confirmingOwnTextFor: first, on: client)
            #expect(try await client.lyrics(for: first, approval: approval) == nil)
        }
    }

    @Test(arguments: ["/subsonic", "/music"])
    func timedClockAndScrubbing(_ path: String) async throws {
        let client = try reader(body: #"""
        [{"synced":false,"line":[{"value":"Plain edition"}]},
         {"synced":true,"offset":250,"line":[
          {"start":1750,"value":"Platform seven"},
          {"start":"bad","value":"Check the clock"},
          {"start":-1,"value":"No time"},
          {"start":2250,"value":"Two tickets"},
          {"start":1950,"value":"Out of order"},
          {"start":92000,"value":"Past the end"}]}]
        """#, path: path)
        let entry = queue().order[0]
        let grant = MusicLyrics.Approval(confirmingOwnTextFor: entry, on: client)
        let lyrics = try #require(try await client.lyrics(for: entry, approval: grant))
        #expect(lyrics.synchronized && lyrics.lines.count == 6)
        #expect(lyrics.lines.map(\.seconds) == [1.5, nil, nil, 2, nil, nil])
        #expect(lyrics.current(at: 1) == nil && lyrics.current(at: 1.5) == 0)
        #expect(lyrics.current(at: 3) == 3 && lyrics.current(at: 1.8) == 0)
        #expect(lyrics.current(at: .nan) == nil)
        #expect(lyrics.lines[3].seekTime(duration: 1.9) == nil)
        #expect(lyrics.lines[3].seekTime(duration: 45) == 2)
    }

    @Test func plainTextPreservesDirectionAndLongLines() async throws {
        let long = String(repeating: "A station on the coast. ", count: 300) + "End."
        let client = try reader(body: #"[{"synced":false,"line":[{"value":"الرصيف"},{"value":"\#(long)","start":100}]}]"#)
        let entry = queue().order[0]
        let grant = MusicLyrics.Approval(confirmingOwnTextFor: entry, on: client)
        let lyrics = try #require(try await client.lyrics(for: entry, approval: grant))
        #expect(!lyrics.synchronized)
        #expect(lyrics.lines.map(\.text) == ["الرصيف", long])
        #expect(lyrics.lines.allSatisfy { $0.seekTime(duration: 60) == nil })
    }
}
#endif
