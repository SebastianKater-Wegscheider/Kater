// SPDX-License-Identifier: MPL-2.0
import Foundation
import UniformTypeIdentifiers

extension OpenSubsonic {
    public func artwork(_ id: MusicID) async throws -> Data {
        guard let transport else { throw MusicLibraryError.invalidRequest }
        let reply = try await transport.receive(artworkRequest(id), limit: HTTP.artworkLimit)
        try reply.checkBinary()
        guard reply.response.statusCode == 200, reply.response.mimeType?.hasPrefix("image/") == true,
              !reply.data.isEmpty else { throw MusicLibraryError.invalidResponse }
        try transport.check()
        return reply.data
    }

    public func stream(_ id: MusicID) async throws -> ListeningStream {
        try await stream(id, suffix: nil)
    }

    public func stream(_ track: MusicTrack) async throws -> ListeningStream {
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
        guard track.localCopy == nil else { throw MusicLibraryError.missing }
        #endif
        return try await stream(track.id, suffix: track.suffix)
    }

    private func stream(_ id: MusicID, suffix: String?) async throws -> ListeningStream {
        guard let transport else { throw MusicLibraryError.invalidRequest }
        let request = try streamRequest(id)
        let probe = try await MusicFile.range(transport, request, offset: 0, count: 1)
        let mime = probe.response.mimeType ?? ""
        let ext: String?
        switch mime {
        case "audio/mpeg": ext = "mp3"
        case "audio/mp4", "audio/x-m4a": ext = "m4a"
        case "audio/flac", "audio/x-flac": ext = "flac"
        case "audio/wav", "audio/x-wav": ext = "wav"
        case "application/octet-stream", "": ext = suffix
        default: ext = UTType(mimeType: mime)?.preferredFilenameExtension ?? suffix
        }
        guard let ext, let type = UTType(filenameExtension: ext), type.conforms(to: .audio),
              let size = probe.size else { throw MusicLibraryError.incompatible }
        let source = MusicFile(transport: transport, request: request, size: size)
        let relay = FileRelay()
        do {
            try transport.check()
            let url = try await relay.start(source: source, path: "", size: size, filename: "track." + ext)
            try transport.check()
            return ListeningStream(url: url, relay: relay, song: (id, readerID))
        } catch {
            await relay.stop()
            throw error
        }
    }
}

/// A range-capable original file. Never hand a credential to AVFoundation.
/// A probe checks the actual length, even when a catalogue supplies a size.
struct MusicFile: FileSource {
    let transport: MusicTransport
    let request: URLRequest
    let size: Int64
    var revision: String?

    static func range(_ transport: MusicTransport, _ input: URLRequest, offset: Int64,
                      count: Int) async throws -> MusicTransport.Reply {
        try validateRead(offset, count)
        var request = input
        request.setValue("bytes=\(offset)-\(offset + Int64(count) - 1)", forHTTPHeaderField: "Range")
        let reply = try await transport.receive(request, limit: max(count, 64 * 1024))
        try reply.checkBinary()
        guard reply.response.statusCode == 206 else { throw MusicLibraryError.incompatible }
        guard let size = reply.size, size > 0, reply.data.count == count,
              let end = try? HTTPFileSource.partialEnd(reply.response, offset: offset, count: count),
              end == offset + Int64(count) else { throw MusicLibraryError.invalidResponse }
        return reply
    }

    func info(_ path: String) async throws -> FileEntry {
        try transport.check()
        return FileEntry(path: "", directory: false, size: size, modified: nil)
    }

    func list(_ path: String) async throws -> [FileEntry] { throw PlaybackIssue.unsupported }

    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        do {
            try validateRead(offset, count)
            guard offset < size else { return Data() }
            let remaining = Int(min(Int64(count), size - offset))
            let reply = try await Self.range(transport, request, offset: offset, count: remaining)
            if let revision, reply.response.value(forHTTPHeaderField: "ETag") != revision { throw DownloadError.changed }
            guard reply.size == size else { throw PlaybackIssue.invalidData }
            return reply.data
        } catch MusicLibraryError.reauthenticate { throw PlaybackIssue.rejected }
        catch MusicLibraryError.missing { throw PlaybackIssue.missing }
        catch MusicLibraryError.timeout, MusicLibraryError.offline { throw PlaybackIssue.offline }
        catch is MusicLibraryError { throw PlaybackIssue.invalidData }
    }
}

private extension MusicTransport.Reply {
    var size: Int64? {
        guard let header = response.value(forHTTPHeaderField: "Content-Range"),
              let total = header.split(separator: "/").last else { return nil }
        return Int64(total)
    }

    func checkBinary() throws {
        switch response.mimeType {
        case "application/json": try OpenSubsonic.checkEnvelope(data)
        case "application/xml", "text/xml":
            // Some servers return a Subsonic XML error even with f=json.
            guard data.count <= 64 * 1024, let xml = String(data: data, encoding: .utf8),
                  !xml.contains("<!DOCTYPE") else { throw MusicLibraryError.invalidResponse }
            let failure = MusicXMLFailure()
            let parser = XMLParser(data: data)
            parser.delegate = failure
            parser.shouldResolveExternalEntities = false
            guard parser.parse(), failure.failed, let code = failure.code else { throw MusicLibraryError.invalidResponse }
            throw OpenSubsonic.failure(code)
        default: return
        }
        throw MusicLibraryError.invalidResponse
    }
}

private final class MusicXMLFailure: NSObject, XMLParserDelegate {
    var failed = false
    var code: Int?
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if name == "subsonic-response" { failed = attributes["status"] == "failed" }
        if name == "error", let value = attributes["code"] { code = Int(value) }
    }
}

#if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
extension OpenSubsonic {
    private func revision(_ probe: MusicTransport.Reply, of track: MusicTrack) throws -> String {
        guard probe.response.statusCode == 206, probe.size == track.size,
              let tag = probe.response.value(forHTTPHeaderField: "ETag"),
              tag.utf8.count <= 255, tag.first == "\"", tag.last == "\"", tag.count > 2,
              tag.utf8.dropFirst().dropLast().allSatisfy({ $0 == 33 || (35...126).contains($0) })
        else { throw DownloadError.version }
        return tag
    }

    /// Check support before offering a transfer. HEAD asks for metadata
    /// only. A streaming lease or a 200 response with no ranges cannot qualify.
    public func supportsDownload(_ track: MusicTrack) async throws -> Bool {
        guard let transport else { return false }
        var request = try await downloadRequest(track)
        request.httpMethod = "HEAD"
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let probe = try await transport.receive(request, limit: 1)
        _ = try revision(probe, of: track)
        return true
    }

    func original(_ track: MusicTrack) async throws -> MusicFile {
        guard let transport else { throw MusicLibraryError.invalidRequest }
        var request = try await downloadRequest(track)
        let probe = try await MusicFile.range(transport, request, offset: 0, count: 1)
        let tag = try revision(probe, of: track)
        guard let size = probe.size else { throw DownloadError.version }
        request.setValue(tag, forHTTPHeaderField: "If-Match")
        return MusicFile(transport: transport, request: request, size: size, revision: tag)
    }
}
#endif
