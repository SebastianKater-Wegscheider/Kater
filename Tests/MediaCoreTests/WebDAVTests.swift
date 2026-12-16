import Foundation
@testable import MediaCore
import Testing

private func row(_ href: String, folder: Bool = false, status: Int = 200) -> String {
    """
    <d:response><d:href>\(href)</d:href>
    <d:propstat><d:prop><d:resourcetype>\(folder ? "<d:collection/>" : "")</d:resourcetype>
    <d:getcontentlength>6442450944</d:getcontentlength></d:prop>
    <d:status>HTTP/1.1 \(status) Status</d:status></d:propstat>
    <d:propstat><d:prop><d:getcontentlength/></d:prop><d:status>HTTP/1.1 404 Missing</d:status></d:propstat>
    </d:response>
    """
}

private func envelope(_ rows: String) -> Data {
    Data("<d:multistatus xmlns:d=\"DAV:\">\(rows)</d:multistatus>".utf8)
}

@Test func webDAVScopeAndNames() throws {
    let path = "/remote.php/dav/files/viewer/Films/"
    let source = try WebDAV(address: "https://cloud.example" + path, username: "viewer", password: "example")
    let listing = row(path, folder: true) + row(path + "M%C3%B8on%20%23%201%20%25.mp4") + row("Series/", folder: true)
    let request = try source.request("", listing: true)
    #expect(request.httpMethod == "PROPFIND" && request.value(forHTTPHeaderField: "Depth") == "1")
    #expect(request.url?.user == nil && request.url?.password == nil && request.url?.query == nil)
    #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Basic ") == true)
    let entries = try source.entries(envelope(listing), path: "", listing: true)
    #expect(entries.map(\.path) == ["Møon # 1 %.mp4", "Series"])
    #expect(entries.first?.size == 6_442_450_944 && entries.last?.directory == true)
    let file = try source.request("Møon # 1 %.mp4", listing: false)
    #expect(file.value(forHTTPHeaderField: "Depth") == "0")
    #expect(file.url?.absoluteString == "https://cloud.example" + path + "M%C3%B8on%20%23%201%20%25.mp4")
    #expect(throws: PlaybackIssue.invalidAddress) {
        try WebDAV(address: "http://cloud.example", username: "viewer", password: "example")
    }
    for bad in ["../secret", "/root", "view//file", "./a", "folder\\secret"] {
        #expect(throws: PlaybackIssue.invalidAddress) { try source.url(bad) }
    }
    for bad in ["https://other.example" + path + "x", "/elsewhere", path + "file%2fname",
                path + "folder/a", path + "name?token=xx"] {
        #expect(throws: PlaybackIssue.invalidData) {
            try source.entries(envelope(listing + row(bad)), path: "", listing: true)
        }
    }
    #expect(throws: PlaybackIssue.rejected) {
        try source.entries(envelope(listing + row("closed", status: 403)), path: "", listing: true)
    }
    #expect(throws: PlaybackIssue.invalidData) {
        try source.entries(Data(envelope(listing).dropLast()), path: "", listing: true)
    }
}

@Test func webDAVLargeDirectory() throws {
    let source = try WebDAV(address: "https://cloud.example/files", username: "viewer", password: "example")
    let rows = row("/files/", folder: true) + (0..<5000).map { row("/files/film-\($0).mkv") }.joined()
    let files = try source.entries(envelope(rows), path: "", listing: true)
    #expect(files.count == 5000 && Set(files.map(\.path)).count == 5000)
}

@Test func fileRelayRangeAndLifetime() async throws {
    #expect(FileRelay.span("Range: bytes=-10", size: 32) == 22..<32)
    #expect(FileRelay.span("Range: bytes=0-9223372036854775807", size: 32) == 0..<32)
    for header in ["Range: bytes=5-3", "Range: bytes=0-1,4-7", "Range: bytes=100-", "Range: items=0-1"] {
        #expect(FileRelay.span(header, size: 32) == nil)
    }
    let folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let data = Data((0..<2_500_001).map { UInt8(truncatingIfNeeded: $0) })
    let name = "A private video.mp4"
    try data.write(to: folder.appending(component: name))
    let source = try LocalFileSource(root: folder)
    let relay = FileRelay()
    let url = try await relay.start(source: source, path: name, size: Int64(data.count))
    #expect(url.host() == "127.0.0.1" && !url.absoluteString.contains("private"))
    do {
        let local = try HTTPFileSource(url: url)
        #expect(try await local.info("").size == Int64(data.count))
        let bytes = try await local.read("", from: 1_000_123, count: 1_200_000)
        #expect(bytes == data[1_000_123..<2_200_123])
        let stray = url.deletingLastPathComponent().appending(component: "other.mp4")
        let (_, response) = try await URLSession.shared.data(from: stray)
        #expect((response as? HTTPURLResponse)?.statusCode == 404)
    } catch {
        await relay.stop()
        throw error
    }
    await relay.stop()
    await #expect(throws: (any Error).self) { try await URLSession.shared.data(from: url) }
}
