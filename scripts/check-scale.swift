import Foundation

@testable import MediaCore

@main struct CheckScale {
    static func main() async throws {
        let count = 10_000
        try await checkFiles(count)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let account = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
        var playlist = "#EXTM3U\n"
        var guide = "<tv>"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss Z"
        let times = (0...24).map { formatter.string(from: now.addingTimeInterval(Double($0) * 3600)) }
        for i in 0..<count {
            playlist += "#EXTINF:-1 tvg-id=\"\(i)\" group-title=\"Region \(i % 100)\",Station \(i)\n/\(i).ts\n"
            for j in 0..<24 {
                let show = i == count - 1 && j == 23 ? "Finale in Zürich" : "News \(j)"
                guide +=
                    "<programme channel=\"\(i)\" start=\"\(times[j])\" stop=\"\(times[j + 1])\"><title>\(show)</title></programme>"
            }
        }
        guide += "</tv>"
        var start = ContinuousClock.now
        var shelf = Shelf()
        shelf.channels = try IPTV(account).parse(Data(playlist.utf8)).channels
        print("Playlist", shelf.channels.count, start.duration(to: .now))
        start = .now
        let shows = try Guide.read(Data(guide.utf8), ids: Set(shelf.channels.map(\.guideID)), now: now)
        shelf.applyGuide(shows, now: now)
        print("XMLTV", shows.values.reduce(0) { $0 + $1.count }, start.duration(to: .now))
        start = .now
        let index = StationIndex(shelf.channels)
        print("Index", index.groups.count, "groups", start.duration(to: .now))
        precondition(index.groups.count == 100 && index.stations(group: "Region 42").count == 100)
        let order = ChannelOrder(index.channels)
        let last = index.channels.last!
        start = .now
        for _ in 0..<10_000 {
            precondition(order.neighbour(of: last.id, forward: true) == index.channels[0].id)
        }
        print("10,000 steps", start.duration(to: .now))
        start = .now
        let hits = try await index.search("Zurich", now: now)
        precondition(hits.count == 1 && hits.first?.channel.id == last.id && hits[0].shows.count == 1)
        print("Future programme search", start.duration(to: .now))
        start = .now
        let matches = try await index.search("Station 9999", now: now, programmes: false)
        precondition(matches.count == 1 && matches[0].channel.id == last.id)
        print("Channel search", start.duration(to: .now))
        let all = try await index.search("News 21", now: now)
        precondition(all.count == count && all.allSatisfy { $0.shows.count == 1 })
    }
}

private struct FolderFixture: FileSource {
    let count: Int

    func list(_ path: String) async throws -> [FileEntry] {
        guard path.isEmpty else { throw PlaybackIssue.invalidData }
        return (0..<count).flatMap { number in
            ["mkv", "en.srt", "fr.forced.vtt"].map { ext in
                FileEntry(path: "Film.\(number).\(ext)", directory: false, size: 8)
            }
        }
    }

    func info(_ path: String) async throws -> FileEntry { throw PlaybackIssue.invalidData }

    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        guard count == 8, offset == 0, path.hasSuffix(".mkv"),
              var number = UInt64(path.split(separator: ".")[1]) else { throw PlaybackIssue.invalidData }
        return withUnsafeBytes(of: &number) { Data($0) }
    }
}

private func checkFiles(_ count: Int) async throws {
    let start = ContinuousClock.now
    let index = try await FileIndex().rebuilding(from: FolderFixture(count: count))
    let indexed = ContinuousClock.now
    precondition(index.videos.count == count && index.videos.allSatisfy { $0.subtitles.count == 2 })
    let matches = index.results(search: "Film.\(count - 1).mkv")
    let searched = ContinuousClock.now
    precondition(matches.count == 1 && matches[0].subtitles.contains("Film.\(count - 1).fr.forced.vtt"))
    print("File index", count, "videos and", 2 * count, "sidecars", start.duration(to: indexed))
    print("File search", indexed.duration(to: searched))
}
