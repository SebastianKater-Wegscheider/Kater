import CryptoKit
import Foundation

/// A full scan is published as a single snapshot. Personal choices are kept
/// separately, so a failed scan or an unplugged drive cannot erase them.
public struct FileIndex: Codable, Sendable {
    public struct Video: Codable, Sendable, Identifiable {
        public let id: String
        public let path: String
        public let title: String
        public let series: String?
        public let season: Int?
        public let episode: Int?
        public let poster: String?
        public let subtitles: [String]
        public let overview: String?
        public let identifiers: [String: String]
        public internal(set) var link: MediaLink.Kind?
        public internal(set) var ratings: [LibraryScore]?
        public internal(set) var hasLocalTitle: Bool?
        public internal(set) var hasLocalSeries: Bool?
    }

    public struct Choices: Codable, Sendable, Equatable {
        public var favourite = false
        public var seconds = 0.0
        public var correctedTitle: String?
        private var cached: TMDB.Match?
        private enum CodingKeys: String, CodingKey {
            case favourite, seconds, correctedTitle, cached = "match"
        }

        public var match: TMDB.Match? {
            get { cached?.valid() == true ? cached : nil }
            set { cached = newValue?.valid() == true ? newValue : nil }
        }

        public init() {}

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(favourite, forKey: .favourite)
            try values.encode(seconds, forKey: .seconds)
            try values.encodeIfPresent(correctedTitle, forKey: .correctedTitle)
            try values.encodeIfPresent(match, forKey: .cached)
        }

        fileprivate func needsRemoval(all: Bool, at now: Date) -> Bool {
            guard let cached else { return false }
            return all || !cached.valid(at: now)
        }
    }

    public private(set) var videos: [Video] = []
    public var choices = [String: Choices]()
    public internal(set) var lookupFolders: Set<String>?
    public init() {}

    public var hasTMDBMatches: Bool { choices.values.contains { $0.match != nil } }

    @discardableResult
    public mutating func removeTMDBMatches(all: Bool = false, at now: Date = .now) -> Bool {
        let keys = choices.compactMap { $0.value.needsRemoval(all: all, at: now) ? $0.key : nil }
        for key in keys { choices[key]?.match = nil }
        return !keys.isEmpty
    }

    /// Keep a full-library search available when folder browsing is disabled.
    public func results(search: String = "", favourites: Bool = false, folder: String? = nil) -> [Video] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty && !favourites && folder == nil { return videos }
        return videos.filter { video in
            if let folder, video.folder != folder { return false }
            let state = choices[video.id] ?? .init()
            if favourites && !state.favourite { return false }
            if term.isEmpty { return true }
            let fields = [video.displaySeries(state) ?? "", video.displayTitle(state), video.title, video.path]
            return fields.joined(separator: " ").localizedStandardContains(term)
        }
    }

    public func subfolders(of parent: String) -> [String] {
        let prefix = parent.isEmpty ? "" : parent + "/"
        var names = Set<String>()
        for video in videos where video.path.hasPrefix(prefix) {
            let suffix = video.path.dropFirst(prefix.count)
            if let slash = suffix.firstIndex(of: "/") { names.insert(String(suffix[..<slash])) }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The scan may have taken minutes. Retain edits made while it ran,
    /// except for online matches superseded by authoritative sidecar IDs.
    public mutating func mergeEdits(since previous: Self, current: Self) {
        for (id, value) in current.choices where previous.choices[id] != value { choices[id] = value }
        for id in previous.choices.keys where current.choices[id] == nil { choices[id] = nil }
        if current.lookupFolders != previous.lookupFolders {
            lookupFolders = current.lookupFolders?.intersection(videos.map(\.folder))
        }
        for video in videos where !video.identifiers.isEmpty && choices[video.id]?.match != nil {
            choices[video.id]?.match = nil
        }
    }

    public func rebuilding(
        from source: any FileSource, excluding excluded: Set<String> = [], singleName: String? = nil
    ) async throws -> FileIndex {
        var next = FileIndex()
        next.choices = choices
        next.lookupFolders = lookupFolders
        var folders = [""]
        var visited = Set<String>()
        var seen = Set<String>()
        while let folder = folders.popLast() {
            try Task.checkCancellation()
            guard visited.insert(folder).inserted else { throw PlaybackIssue.invalidData }
            let entries: [FileEntry]
            if singleName != nil {
                entries = [try await source.info("")]
            } else {
                entries = try await source.list(folder).filter { !excluded.contains($0.path) }
            }
            folders += entries.filter(\.directory).map(\.path)
            let files = entries.filter { !$0.directory }
            var paths = [String: String]()
            for file in files { paths[file.name.lowercased()] = file.path }
            // Index every matching stem once. Both "Title.srt" and
            // "Title.en.forced.srt" match "Title", even when it contains dots.
            let stems = Set(files.map { ($0.name as NSString).deletingPathExtension.lowercased() })
            var captions = [String: [String]]()
            for file in files {
                let name = file.name.lowercased()
                guard ["srt", "vtt", "ass", "ssa"].contains((name as NSString).pathExtension) else { continue }
                for dot in name.indices where name[dot] == "." {
                    let prefix = String(name[..<dot])
                    if stems.contains(prefix) { captions[prefix, default: []].append(file.path) }
                }
            }
            var metadata = [String: ([String: String], [LibraryScore])]()
            for file in files {
                try Task.checkCancellation()
                let name = singleName ?? file.name
                let ext = (name as NSString).pathExtension.lowercased()
                guard ["mkv", "mp4", "m4v", "mov", "webm", "avi", "ts", "m2ts", "strm", "strmlnk"].contains(ext) else { continue }
                let link = MediaLink.Kind(rawValue: ext)
                if link != nil && !(source is LocalFileSource) { continue }
                if link != nil, !(1...8192).contains(file.size ?? 0) { continue }
                let base = (name as NSString).deletingPathExtension
                let stem = base.lowercased()
                if file.size == 0 { continue }
                let id = try await Self.fingerprint(file, source: source)
                guard seen.insert(id).inserted else { continue }
                var info = [String: String]()
                var ratings = [LibraryScore]()
                if let path = paths[stem + ".nfo"] ?? paths["movie.nfo"] {
                    if let cached = metadata[path] {
                        (info, ratings) = cached
                    } else {
                        let bytes = try await source.read(path, from: 0, count: 512 * 1024)
                        (info, ratings) = NFO.metadata(bytes)
                        if path == paths["movie.nfo"] { metadata[path] = (info, ratings) }
                    }
                }
                let parsed = Self.parse(base)
                let season = info["season"].flatMap(Int.init) ?? parsed.season
                let episode = info["episode"].flatMap(Int.init) ?? parsed.episode
                let poster = [stem + "-poster.jpg", stem + ".jpg", stem + ".png", "poster.jpg", "poster.png", "folder.jpg"]
                    .compactMap { paths[$0] }.first
                let sidecars = captions[stem]?.sorted() ?? []
                var ids = [String: String]()
                for name in ["imdb", "tmdb", "tvdb"] { ids[name] = info[name + "id"] }
                let video = Video(id: id, path: file.path, title: info["title"] ?? parsed.title,
                    series: info["showtitle"] ?? parsed.series, season: season, episode: episode,
                    poster: poster, subtitles: sidecars, overview: info["plot"], identifiers: ids, link: link,
                    ratings: ratings.isEmpty ? nil : ratings, hasLocalTitle: info["title"] != nil,
                    hasLocalSeries: info["showtitle"] != nil)
                if !ids.isEmpty, next.choices[id]?.match != nil { next.choices[id]?.match = nil }
                next.videos.append(video)
            }
        }
        try Task.checkCancellation()
        next.lookupFolders = lookupFolders?.intersection(next.videos.map(\.folder))
        next.videos.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return next
    }

    // Hash the full content for small files. For large videos use length and
    // three bounded windows as a local lookup hint. Never use this for server matches.
    private static func fingerprint(_ file: FileEntry, source: any FileSource) async throws -> String {
        guard let size = file.size, size > 0 else { throw PlaybackIssue.invalidData }
        let block = 64 * 1024
        let offsets: [Int64] = size <= 3 * block ? [0] : [0, (size - Int64(block)) / 2, size - Int64(block)]
        var hash = SHA256()
        hash.update(data: Data(String(size).utf8))
        for offset in offsets {
            let count = offsets.count == 1 ? Int(size) : block
            let bytes = try await source.read(file.path, from: offset, count: count)
            guard bytes.count == count else { throw PlaybackIssue.invalidData }
            hash.update(data: bytes)
        }
        return lowercaseHex(hash.finalize())
    }

    private static func parse(_ stem: String) -> (title: String, series: String?, season: Int?, episode: Int?) {
        func cleaned(_ part: String) -> String {
            part.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-")))
        }
        guard let code = stem.range(of: #"(?i)\bS[0-9]{1,3}E[0-9]{1,4}\b"#, options: .regularExpression)
            ?? stem.range(of: #"(?i)S[0-9]{1,3}E[0-9]{1,4}"#, options: .regularExpression)
        else { return (cleaned(stem), nil, nil, nil) }
        let numbers = stem[code].uppercased().dropFirst().split(separator: "E")
        let series = cleaned(String(stem[..<code.lowerBound]))
        let title = cleaned(String(stem[code.upperBound...]))
        return (title.isEmpty ? String(stem[code]) : title, series.isEmpty ? nil : series,
            Int(numbers[0]), Int(numbers[1]))
    }
}

private final class NFO: NSObject, XMLParserDelegate {
    private var fields = [String: String]()
    private var field = ""
    private var text = ""

    private var rating: (LibraryScore.Source, Int)?
    private var scores = [LibraryScore]()

    static func metadata(_ data: Data) -> ([String: String], [LibraryScore]) {
        guard !data.isEmpty, let xml = String(data: data, encoding: .utf8),
            !xml.localizedCaseInsensitiveContains("<!DOCTYPE") else { return ([:], []) }
        let reader = NFO()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        return parser.parse() ? (reader.fields, reader.scores) : ([:], [])
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        field = elementName.lowercased()
        if field == "rating" {
            rating = nil
            if let source = LibraryScore.nfo(attributeDict["name"] ?? ""), let scale = Int(attributeDict["max"] ?? "") {
                rating = (source, scale)
            }
        }
        if field == "uniqueid", let type = attributeDict["type"] { field = type.lowercased() + "id" }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { text += String(decoding: data, as: UTF8.self) }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName.lowercased() == "rating" { rating = nil }
        if field == "value", let (source, scale) = rating, let score = LibraryScore(source, value: Double(value), scale: scale),
           !scores.contains(where: { $0.source == source }) {
            scores.append(score)
        }
        if !value.isEmpty && ["title", "plot", "showtitle", "season", "episode", "imdbid", "tmdbid", "tvdbid"].contains(field) {
            fields[field] = value
        }
        field = ""
    }
}
