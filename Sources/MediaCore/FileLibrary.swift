import AVFoundation
import Foundation

/// A scope stays open for the entire scan or playback, including asynchronous
/// decoder teardown. Files from an already accessible container need no lease.
public final class FileAccess: Sendable {
    public let root: URL
    private let scoped: Bool
    fileprivate let relay: FileRelay?
    public init(_ root: URL) {
        self.root = root
        scoped = root.startAccessingSecurityScopedResource()
        relay = nil
    }
    init(streaming url: URL, relay: FileRelay) {
        root = url
        scoped = false
        self.relay = relay
    }
    deinit {
        if scoped { root.stopAccessingSecurityScopedResource() }
        if let relay { Task { await relay.stop() } }
    }
}

public enum NetworkShare: Codable, Sendable {
    case smb(SMBShare)
    case nfs(NFSShare)

    public var source: any FileSource {
        switch self {
        case .smb(let server): server
        case .nfs(let server): server
        }
    }

    var label: String {
        switch self {
        case .smb(let s): "SMB · \(s.host)/\(s.share)" + (s.folder.isEmpty ? "" : "/" + s.folder)
        case .nfs(let s): "NFS · \(s.host)\(s.exportPath)"
        }
    }

    func sameLocation(as other: Self) -> Bool {
        switch (self, other) {
        case (.smb(let a), .smb(let b)): a.sameLocation(as: b)
        case (.nfs(let a), .nfs(let b)):
            a.host == b.host && a.port == b.port && a.exportPath == b.exportPath && a.mountPort == b.mountPort
        default: false
        }
    }
}

public struct FileLibrary: Codable, Identifiable, Sendable {
    public let id: UUID
    public private(set) var name: String
    private var bookmark: Data
    public private(set) var webDAV: WebDAV?
    public private(set) var share: NetworkShare?
    public var index: FileIndex

    private var remote: (any FileSource)? {
        if let share { return share.source }
        return webDAV
    }

    public init(share: NetworkShare, reconnecting old: Self? = nil) async throws {
        if let old, old.share?.sameLocation(as: share) != true { throw PlaybackIssue.rejected }
        id = old?.id ?? UUID()
        name = share.label
        bookmark = Data()
        self.share = share
        index = try await (old?.index ?? FileIndex()).rebuilding(from: share.source)
    }

    #if !os(tvOS)
    public init(opening root: URL) async throws {
        let access = FileAccess(root)
        defer { withExtendedLifetime(access) {} }
        id = UUID()
        name = root.lastPathComponent
        bookmark = try Self.bookmark(root)
        index = try await Self.scan(root, previous: FileIndex())
    }

    #endif

    public init(webDAV: WebDAV, reconnecting old: Self? = nil) async throws {
        if let old {
            guard old.webDAV?.root == webDAV.root, old.webDAV?.username == webDAV.username else {
                throw PlaybackIssue.rejected
            }
        }
        id = old?.id ?? UUID()
        name = webDAV.root.lastPathComponent + " · " + (webDAV.root.host() ?? "WebDAV")
        bookmark = Data()
        self.webDAV = webDAV
        index = try await (old?.index ?? FileIndex()).rebuilding(from: webDAV)
    }

    #if !os(tvOS)
    private static func bookmark(_ root: URL) throws -> Data {
        #if os(macOS)
            return try root.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
            return try root.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    private func resolve() throws -> (FileAccess, Bool) {
        var stale = false
        #if os(macOS)
            let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
        #else
            let options: URL.BookmarkResolutionOptions = [.withoutUI]
        #endif
        let url = try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil,
            bookmarkDataIsStale: &stale)
        return (FileAccess(url), stale)
    }

    private static func scan(_ root: URL, previous: FileIndex) async throws -> FileIndex {
        let source = try LocalFileSource(root: root)
        let info = try await source.info("")
        let result = try await previous.rebuilding(from: source, singleName: info.directory ? nil : root.lastPathComponent)
        if !info.directory && result.videos.isEmpty { throw PlaybackIssue.unsupported }
        return result
    }

    #endif

    public func rescanning(reconnecting url: URL? = nil) async throws -> Self {
        if let share {
            guard url == nil else { throw PlaybackIssue.invalidAddress }
            return try await Self(share: share, reconnecting: self)
        }
        if let webDAV {
            guard url == nil else { throw PlaybackIssue.invalidAddress }
            return try await Self(webDAV: webDAV, reconnecting: self)
        }
        #if os(tvOS)
        throw PlaybackIssue.unsupported
        #else
        let (access, stale) = try url.map { (FileAccess($0), true) } ?? resolve()
        defer { withExtendedLifetime(access) {} }
        var result = self
        result.index = try await Self.scan(access.root, previous: index)
        if url != nil { result.index.lookupFolders = nil }
        result.name = access.root.lastPathComponent
        if stale { result.bookmark = try Self.bookmark(access.root) }
        return result
        #endif
    }

    public func image(for video: FileIndex.Video) async throws -> Data? {
        guard let poster = video.poster else { return nil }
        if let remote {
            guard let size = try await remote.info(poster).size, size > 0, size <= 4_194_304 else { return nil }
            return try await remote.read(poster, from: 0, count: Int(size))
        }
        #if os(tvOS)
        return nil
        #else
        let (access, _) = try resolve()
        defer { withExtendedLifetime(access) {} }
        let source = try LocalFileSource(root: access.root)
        guard let size = try await source.info(poster).size, size > 0, size <= 4_194_304 else { return nil }
        return try await source.read(poster, from: 0, count: Int(size))
        #endif
    }

    public func destination(for video: FileIndex.Video) async throws -> MediaLink {
        #if os(tvOS)
        throw PlaybackIssue.unsupported
        #else
        guard remote == nil, let kind = video.link,
            index.videos.contains(where: { $0.id == video.id && $0.path == video.path && $0.link == kind })
        else { throw PlaybackIssue.missing }
        let (access, _) = try resolve()
        defer { withExtendedLifetime(access) {} }
        let source = try LocalFileSource(root: access.root)
        return try await MediaLink(data: source.read(video.path, from: 0, count: 8193), kind: kind)
        #endif
    }

    public func open(_ video: FileIndex.Video, subtitles: String? = nil, confirmed: MediaLink? = nil) async throws -> FilePlayback {
        if video.link != nil {
            guard let confirmed, confirmed.kind == .strm, try await destination(for: video) == confirmed
            else { throw PlaybackIssue.invalidAddress }
        } else if confirmed != nil { throw PlaybackIssue.invalidAddress }
        guard index.videos.contains(where: { $0.id == video.id && $0.path == video.path }) else { throw PlaybackIssue.missing }
        let access: FileAccess
        let file: URL
        let source: any FileSource
        if let remote {
            let info = try await remote.info(video.path)
            guard !info.directory, let size = info.size, size > 0 else { throw PlaybackIssue.missing }
            let relay = FileRelay()
            file = try await relay.start(source: remote, path: video.path, size: size, modified: info.modified)
            access = FileAccess(streaming: file, relay: relay)
            source = remote
        } else {
            #if os(tvOS)
            throw PlaybackIssue.unsupported
            #else
            let (local, _) = try resolve()
            let folder = try LocalFileSource(root: local.root)
            access = local
            file = try folder.url(video.path)
            guard try await !folder.info(video.path).directory else { throw PlaybackIssue.missing }
            source = folder
            #endif
        }
        var captions: Captions?
        if let subtitles, video.subtitles.contains(subtitles) {
            let bytes = try await source.read(subtitles, from: 0, count: 4_194_304)
            let track = Captions(vtt: String(decoding: bytes, as: UTF8.self))
            guard !track.isEmpty else { throw PlaybackIssue.unsupported }
            captions = track
        }
        let local = index.choices[video.id] ?? FileIndex.Choices()
        let item = Film(id: id.uuidString + "/" + video.id, itemID: video.id,
            title: video.displayTitle(local), series: video.displaySeries(local), seriesID: video.series,
            episode: video.episode.map { "S\(video.season ?? 1) E\($0)" }, overview: video.overview ?? local.match?.overview ?? "",
            position: local.seconds, duration: 0, imageID: nil, year: local.match?.year,
            seasonNumber: video.season, episodeNumber: video.episode)
        return FilePlayback(access: access, library: id, url: confirmed?.url ?? file, item: item, captions: captions)
    }
}

public struct FilePlayback: Sendable {
    private let access: FileAccess
    public var usesRelay: Bool { access.relay != nil }
    public var relayFailure: PlaybackIssue? { get async { await access.relay?.failure } }
    public let library: UUID
    public let url: URL
    public let item: Film
    public let captions: Captions?
    public private(set) var download: OfflineCopy?

    init(access: FileAccess, library: UUID, url: URL, item: Film, captions: Captions?) {
        self.access = access
        self.library = library
        self.url = url
        self.item = item
        self.captions = captions
    }

    #if DEBUG && (os(macOS) || targetEnvironment(simulator))
        /// A rejected choice for the UI tests. No file or provider is opened.
        public static func deniedPreview(network: Bool) -> Self {
            let id = UUID()
            let url = network ? URL(string: "https://files.invalid/Hill.mp4")!
                              : FileManager.default.temporaryDirectory.appending(component: "Hill.mp4")
            let item = Film(id: id.uuidString + "/Hill", itemID: "Hill", title: "Hill.mp4", series: nil, seriesID: nil,
                            episode: nil, overview: "", position: 42, duration: 600, imageID: nil, year: nil)
            return Self(access: FileAccess(url), library: id, url: url, item: item, captions: nil)
        }
    #endif

    public init(download: OfflineCopy, directory: URL, film: Film) throws {
        let file = download.file(in: directory)
        guard download.film.id == film.id, download.hasCompleteFile(in: directory)
        else { throw DownloadError.damaged }
        self.init(access: FileAccess(file), library: download.id, url: file, item: film, captions: nil)
        self.download = download
    }

    public func ticket(enableMPV: Bool, preferMPV: Bool = false) async throws -> Ticket {
        try Task.checkCancellation()
        var film = item
        let ext = url.pathExtension.lowercased()
        let file = url.isFileURL || usesRelay
        // Explicit mpv retries, downloads and Matroska files need no Apple
        // probe. The player supplies the duration once it has opened the file.
        var useMPV = enableMPV && (download != nil || (file && (preferMPV || ext == "mkv" || ext == "webm")))
        if !useMPV {
            let asset = AVURLAsset(url: url)
            let native = (try? await asset.load(.isPlayable)) == true
            try Task.checkCancellation()
            guard native || enableMPV else { throw PlaybackIssue.unsupported }
            if native, let duration = try? await asset.load(.duration).seconds, duration.isFinite { film.duration = duration }
            useMPV = !native || (enableMPV && preferMPV)
            if !useMPV, enableMPV, file, ["mp4", "m4v", "mov"].contains(ext),
                (try? await asset.loadTracks(withMediaType: .audio))?.isEmpty == true {
                // A failed metadata check must not block a playable silent movie.
                useMPV = (try? await MovieAudio.isPresent(at: url)) == true
            }
            try Task.checkCancellation()
        }
        return Ticket(item: film, url: url, session: UUID().uuidString, mediaSource: item.itemID, route: .direct,
            audio: download?.audio ?? [], captions: download?.captions ?? [], audioIndex: download?.audioIndex,
            captionIndex: download?.captionIndex ?? -1,
            engine: useMPV ? .mpv : .avPlayer, supportsMPV: enableMPV)
    }
}

extension Ticket {
    public func withFileDuration(_ duration: Double) -> Ticket {
        guard url.isFileURL || url.host() == "127.0.0.1", duration.isFinite, duration > 0 else { return self }
        var film = item
        film.duration = duration
        return Ticket(item: film, url: url, session: session, mediaSource: mediaSource, route: route,
            audio: audio, captions: captions, audioIndex: audioIndex, captionIndex: captionIndex,
            engine: engine, supportsMPV: supportsMPV)
    }
}
