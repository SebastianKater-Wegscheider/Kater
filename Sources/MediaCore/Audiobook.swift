// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import Foundation

/// A provider can reuse a catalogue ID for a different recording.
public struct Audiobook: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let author: String?
    public let narrator: String?
    public let duration: Double
    public let hasCover: Bool
    public var progress: ListeningPosition?
    public var series: AudiobookSeries.Membership?
    /// Library metadata only. An import or rescan does not change the recording.
    public internal(set) var addedAt: Date?
    var fileCount: Int?
    var files: Recording.Files?
    #if !KATER_IOS15 && (KATER_TEST || DEBUG)
    public internal(set) var asin: String?
    public internal(set) var language: String?
    public internal(set) var abridged: Bool?
    #endif

    /// Downloads and their retained checkpoints need expanded file metadata.
    /// Older catalogues have neither the ordered manifest nor a track count.
    public struct Recording: Codable, Hashable, Sendable {
        enum Files: Codable, Hashable, Sendable {
            case verified([BookDownload.Part])
            case unavailable
        }

        public let id: String
        let title: String
        let author: String?
        let narrator: String?
        let duration: Double
        let count: Int?
        let files: Files?

        public func matches(_ other: Self) -> Bool {
            guard id == other.id, title == other.title, author == other.author, narrator == other.narrator,
                  abs(duration - other.duration) < 2 else { return false }
            if let count, let second = other.count, count != second { return false }
            if files == .unavailable || other.files == .unavailable { return files == other.files }
            guard let files, let second = other.files else { return true }
            return files == second
        }
    }

    public var recording: Recording {
        Recording(id: id, title: title, author: author, narrator: narrator, duration: duration,
                  count: fileCount, files: files)
    }

    public var needsFileCheck: Bool { files == .unavailable }

    /// Only remove a redundant prefix when it agrees with the provider's metadata.
    public var episodeTitle: String {
        guard let series, let number = series.sequence else { return title }
        for label in ["Folge", "Episode"] {
            let prefix = "\(series.name) – \(label) \(number) – "
            if title.hasPrefix(prefix), title.count > prefix.count {
                return String(title.dropFirst(prefix.count))
            }
        }
        return title
    }

    public func matches(_ text: String) -> Bool {
        [title, author, narrator].compactMap { $0 }.contains { $0.localizedStandardContains(text) }
    }

    public static func lastInProgress(in books: [Audiobook]) -> Audiobook? {
        books.lazy.filter { book in
            guard let position = book.progress else { return false }
            return position.resume > 0 && position.resume < book.duration
        }.max { ($0.progress?.updated ?? .distantPast) < ($1.progress?.updated ?? .distantPast) }
    }
}

public struct AudiobookSeries: Identifiable, Sendable {
    public struct ID: Hashable, Codable, Sendable {
        public let library: String
        public let series: String

        public init(library: String, series: String) {
            self.library = library
            self.series = series
        }
    }

    public struct Membership: Codable, Equatable, Sendable {
        public let id: ID
        public let name: String
        public let sequence: String?

        public init(id: ID, name: String, sequence: String?) {
            self.id = id
            self.name = name
            self.sequence = sequence
        }
    }

    public let id: ID
    public let name: String
    public let episodes: [Audiobook]
    public let inProgress: Audiobook?

    public var lastPlayed: Audiobook? {
        episodes.lazy.filter { $0.progress != nil }.max {
            ($0.progress?.updated ?? .distantPast) < ($1.progress?.updated ?? .distantPast)
        }
    }

    public func after(_ book: Audiobook) -> Audiobook? {
        guard book.series?.id == id,
              let index = episodes.firstIndex(where: { $0.recording.matches(book.recording) }),
              episodes.indices.contains(index + 1) else { return nil }
        return episodes[index + 1]
    }
}

/// A projection of the playable recordings. Series never own playback state.
public struct AudiobookShelf: Sendable {
    public let series: [AudiobookSeries]
    public let singles: [Audiobook]
    public let recentlyAdded: [Audiobook]

    public init(books: [Audiobook]) {
        // Keep only the newest 18 while indexing a potentially very large shelf.
        // Equal timestamps have a stable order even if pages arrive differently.
        var newest: [(date: Date, id: String, book: Audiobook)] = []
        for book in books {
            guard let date = book.addedAt else { continue }
            if newest.count == 18, let last = newest.last,
               date < last.date || (date == last.date && book.id >= last.id) { continue }
            let index = newest.firstIndex { date > $0.date || (date == $0.date && book.id < $0.id) }
            newest.insert((date, book.id, book), at: index ?? newest.endIndex)
            if newest.count > 18 { newest.removeLast() }
        }
        recentlyAdded = newest.map { $0.book }
        let groups = Dictionary(grouping: books, by: { $0.series?.id })
        singles = groups[nil] ?? []
        series = groups.compactMap { key, members -> AudiobookSeries? in
            guard let key, let name = members.first?.series?.name else { return nil }
            return AudiobookSeries(id: key, name: name, episodes: members.sorted(by: Self.precedes),
                                   inProgress: Audiobook.lastInProgress(in: members))
        }.sorted {
            if $0.name != $1.name { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if $0.id.library != $1.id.library { return $0.id.library < $1.id.library }
            return $0.id.series < $1.id.series
        }
    }

    private static func precedes(_ a: Audiobook, _ b: Audiobook) -> Bool {
        switch (a.series?.sequence, b.series?.sequence) {
        case let (lhs?, rhs?):
            let order = lhs.compare(rhs, options: .numeric)
            if order != .orderedSame { return order == .orderedAscending }
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        let order = a.title.localizedStandardCompare(b.title)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }
}

public struct ListeningPosition: Codable, Equatable, Sendable {
    public let seconds: Double
    public let finished: Bool
    public let updated: Date

    public init(seconds: Double, finished: Bool, updated: Date = .now) {
        self.seconds = seconds
        self.finished = finished
        self.updated = updated
    }

    public var resume: Double { finished ? 0 : seconds }
}

public struct ListeningCheckpoint: Codable, Equatable, Sendable {
    public var position: ListeningPosition
    public var baseline: ListeningPosition?
    public let duration: Double
    public var pending: Bool
    public var fromDownload: Bool?
    public var recording: Audiobook.Recording?

    public init(position: ListeningPosition, baseline: ListeningPosition?, duration: Double, pending: Bool) {
        self.position = position
        self.baseline = baseline
        self.duration = duration
        self.pending = pending
    }

    public enum Choice: Equatable, Sendable { case local, server, ask }

    private func fits(duration current: Double) -> Bool {
        duration.isFinite && duration > 0 && current.isFinite && current > 0 &&
            abs(current - duration) < 2 && position.seconds.isFinite &&
            position.seconds >= 0 && position.seconds <= min(duration, current)
    }

    /// An item ID can be reused for a different recording. Keep the download's
    /// checkpoint pending until a compatible edition is in the catalogue again.
    public func downloadTarget(for id: String, in catalogue: [Audiobook]) -> Audiobook? {
        guard pending, fromDownload == true, let book = catalogue.first(where: { $0.id == id }),
              recording?.matches(book.recording) != false, fits(duration: book.duration) else { return nil }
        return book
    }

    /// A later seek on this download still needs uploading, now against the
    /// confirmed baseline. Never transfer an acknowledgement to another session.
    public mutating func acknowledgeDownload(_ sent: Self, at confirmed: ListeningPosition,
                                             for id: String, in catalogue: [Audiobook]) -> Bool {
        guard pending, fromDownload == true, duration == sent.duration, baseline == sent.baseline, recording == sent.recording,
              let current = sent.downloadTarget(for: id, in: catalogue), fits(duration: current.duration)
        else { return false }
        pending = position != sent.position
        baseline = confirmed
        return true
    }

    /// A rewind is a valid edit. Never use max(local, remote).
    public func choice(remote: ListeningPosition?, duration current: Double) -> Choice {
        guard fits(duration: current) else { return .server }
        guard let remote else { return .local }
        if remote.finished == position.finished && abs(remote.seconds - position.seconds) < 1 { return .server }
        if pending {
            if let baseline, remote.finished == baseline.finished, abs(remote.seconds - baseline.seconds) < 1 {
                return .local
            }
            return .ask
        }
        return .server
    }
}

public struct ListeningSession: Sendable {
    public struct Track: Sendable {
        public let offset: Double
        public let duration: Double
        let file: any FileSource
        let filename: String
        let size: Int64?
    }

    public struct Chapter: Identifiable, Sendable, Codable, Equatable {
        public var id: Double { start }
        public let start: Double
        public let end: Double
        public let title: String?
    }

    public let id: String
    public let duration: Double
    public let tracks: [Track]
    public let chapters: [Chapter]
    public private(set) var progress: ListeningPosition?

    public func withProgress(_ position: ListeningPosition) -> Self {
        var updated = self
        updated.progress = position
        return updated
    }

    init(id: String, tracks: [Track], chapters: [Chapter], progress: ListeningPosition?) throws {
        var cursor = 0.0
        guard !tracks.isEmpty else { throw PlaybackIssue.unsupported }
        for track in tracks {
            guard track.offset.isFinite, track.offset >= 0, abs(track.offset - cursor) < 0.25,
                track.duration.isFinite, track.duration > 0 else { throw PlaybackIssue.invalidData }
            cursor = track.offset + track.duration
        }
        guard cursor > 0, cursor < 1e9 else { throw PlaybackIssue.invalidData }
        self.id = id
        self.tracks = tracks
        self.duration = cursor
        self.progress = progress
        self.chapters = Self.validChapters(chapters, duration: cursor)
    }

    // Both the detail page and the player use the book clock and unique start times.
    static func validChapters(_ chapters: [Chapter], duration: Double) -> [Chapter] {
        var lastEnd = 0.0
        return chapters.filter { chapter in
            guard chapter.start >= lastEnd, chapter.start < duration,
                  chapter.end > chapter.start, chapter.end <= duration + 0.25 else { return false }
            lastEnd = chapter.end
            return true
        }
    }

    public func track(at seconds: Double) -> Int {
        tracks.lastIndex { $0.offset <= seconds } ?? 0
    }

    public func chapter(at seconds: Double) -> Chapter? {
        chapters.first { $0.start <= seconds && seconds < $0.end }
    }

    /// Keep library edits authoritative. For a single MPEG-4 recording the
    /// file's chapter times already use the book clock, including after a seek.
    public func readingChapters(from url: URL) async -> Self {
        guard chapters.isEmpty, tracks.count == 1,
              ["m4b", "m4a", "mp4"].contains((tracks[0].filename as NSString).pathExtension.lowercased())
        else { return self }
        let asset = AVURLAsset(url: url)
        // Untagged QuickTime titles use "und". Some files contain titles
        // only in the book's language, unrelated to the interface language.
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty else { return self }
        let languages = Locale.preferredLanguages + locales.map(\.identifier)
        guard let groups = try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: languages)
        else { return self }
        var embedded: [Chapter] = []
        for group in groups {
            if Task.isCancelled { return self }
            let range = group.timeRange
            let start = range.start.seconds
            let end = range.end.seconds
            guard start.isFinite, end.isFinite, start >= 0, end <= duration + 0.25 else { continue }
            let title = group.items.first { $0.commonKey == .commonKeyTitle }
            let text = try? await title?.load(.stringValue)
            embedded.append(Chapter(start: start, end: min(end, duration), title: text))
        }
        return (try? Self(id: id, tracks: tracks, chapters: embedded, progress: progress)) ?? self
    }

    public func stream(track index: Int) async throws -> ListeningStream {
        guard tracks.indices.contains(index) else { throw PlaybackIssue.invalidData }
        let track = tracks[index]
        let size: Int64?
        if let known = track.size, known > 0 { size = known }
        else { size = try await track.file.info("").size }
        guard let size, size > 0 else { throw PlaybackIssue.unsupported }
        let relay = FileRelay()
        let url = try await relay.start(source: track.file, path: "", size: size, filename: track.filename)
        return ListeningStream(url: url, relay: relay)
    }
}

/// AVPlayer receives a temporary loopback URL for server media, or the
/// verified on-device file for a local recording. Credentials stay private.
public final class ListeningStream: Sendable {
    public let url: URL
    private let relay: FileRelay?
    private let song: (id: MusicID, reader: UUID, file: UUID?)?
    private let preview: MusicPipe?
    public var canReuse: Bool { preview?.usable ?? true }

    /// A failed provider range read is otherwise reported as a broken
    /// loopback connection by AVFoundation. Keep the upstream URL private.
    public var failure: PlaybackIssue? { get async { await relay?.failure } }

    init(url: URL, relay: FileRelay?, song: (MusicID, UUID)? = nil, file: UUID? = nil, preview: MusicPipe? = nil) {
        self.preview = preview
        self.url = url
        self.relay = relay
        self.song = song.map { ($0.0, $0.1, file) }
    }

    /// A prepared stream may not cross a recording, file revision or login.
    public func matches(_ track: MusicTrack, readerID: UUID) -> Bool {
        guard let song, song.id == track.id, song.reader == readerID else { return false }
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
        return song.file == track.localCopy
        #else
        return song.file == nil
        #endif
    }

    deinit { if let relay { Task { await relay.stop() } } }
}

public protocol AudiobookProvider: Sendable {
    func catalogue() async throws -> [Audiobook]
    func cover(_ book: Audiobook) async throws -> Data
    func open(_ book: Audiobook) async throws -> ListeningSession
    /// Absolute book time and real time listened are distinct. A nil position
    /// closes an abandoned session without committing a new position.
    func report(_ session: ListeningSession, position: Double?, listened: Double, close: Bool) async throws
}
