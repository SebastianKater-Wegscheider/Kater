import Foundation

@testable import MediaCore

@main struct CheckScale {
    static func main() async throws {
        let count = 10_000
        try await checkFiles(count)
        try await checkStructuredLineup()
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
        if CommandLine.arguments.contains("--guide-refresh") {
            // Reparse independently so equality cannot rely on shared array storage.
            let repeated = try Guide.read(Data(guide.utf8), ids: Set(shelf.channels.map(\.guideID)), now: now)
            let size = try Vault.seal(shelf, key: Data(repeating: 71, count: 32)).count
            var refreshed = shelf
            start = .now
            let changed = try refreshed.mergeGuide((repeated, [:]), now: now.addingTimeInterval(60))
            let merged = ContinuousClock.now
            precondition(!changed)
            shelf.adoptGuideTiming(from: refreshed)
            let published = ContinuousClock.now
            precondition(shelf.guideLastUpdated == now.addingTimeInterval(60))
            print("Unchanged XMLTV", start.duration(to: merged), "timing update", merged.duration(to: published),
                  "encrypted bytes avoided", size)
        }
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


private func checkStructuredLineup() async throws {
    let count = 100_000
    let account = try Account(source: .playlist, address: "https://example.invalid/big.m3u")
    var playlist = "#EXTM3U\n"
    for group in 0..<500 {
        let name = "Area \(group / 10)| League \(group % 10) ᵁᴴᴰ"
        playlist += "#EXTINF:-1 group-title=\"\(name)\",### League ###\n/section\(group).ts\n"
        for n in 0..<200 {
            let id = group * 200 + n
            let quality = n.isMultiple(of: 2) ? "ᴴᴰ" : "4K"
            playlist += "#EXTINF:-1 group-title=\"\(name)\",Field \(id / 2) \(quality)\n/\(id).ts\n"
        }
    }
    let started = ContinuousClock.now
    let channels = try IPTV(account).parse(Data(playlist.utf8)).channels
    let parsed = ContinuousClock.now
    var state = LivePreferences()
    state.organisation.combine = true
    state.organisation.preferred = .ultraHD
    let index = StationIndex(channels, preferences: state)
    let ready = ContinuousClock.now
    precondition(index.channels.count == count && index.headings.count >= 500)
    precondition(index.liveGroups.count == 500 && index.lineup.count == 50_000)
    precondition(index.lineup.last?.id == channels.last?.id)
    precondition(LiveGroup.sections(index.liveGroups, folders: true).count == 50)
    precondition(index.matchingGroups("UHD").count == 500)
    let start = ContinuousClock.now
    let hits = try await index.liveSearch("field 49999 uhd", scope: "", preferences: state, favourites: [], now: .now)
    let global = ContinuousClock.now
    let scoped = try await index.liveSearch("field 49999 hd", scope: index.liveGroups[499].id,
        preferences: state, favourites: [], now: .now)
    let end = ContinuousClock.now
    precondition(hits.stations.count == 1 && hits.stations.first?.id == channels.last?.id)
    precondition(scoped.stations.count == 1 && scoped.stations.first?.id == channels[count + 498].id)
    print("Structured lineup", count, "channels, 500 groups, 50 folders, 50000 combined rows")
    print("Import", started.duration(to: parsed), "Index", parsed.duration(to: ready))
    print("Global quality search", start.duration(to: global), "Scoped alternative", global.duration(to: end))
}
