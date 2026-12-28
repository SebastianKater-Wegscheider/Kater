import AVFoundation
import CryptoKit
import Foundation
@testable import MediaCore
import Testing

private actor PairingFixture {
    var key: Curve25519.Signing.PublicKey?
    var kid: String?
    var polls = 0
    var machine = "serverA"
    var client: String?
    func replaceMachine() { machine = "other" }

    static func decode(_ text: String) throws -> Data {
        let s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return try #require(Data(base64Encoded: s + String(repeating: "=", count: (4 - s.count % 4) % 4)))
    }

    func handle(_ request: URLRequest) throws -> Data {
        let url = try #require(request.url)
        let token = request.value(forHTTPHeaderField: "X-Plex-Token")
        let device = try #require(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier"))
        if client == nil { client = device }
        #expect(client == device)
        #expect(!url.absoluteString.contains("grant-"))
        switch url.path {
        case "/api/v2/pins":
            #expect(url.host() == "clients.plex.tv" && token == nil && request.httpMethod == "POST")
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            let jwk = try #require(body["jwk"] as? [String: String])
            kid = jwk["kid"]
            key = try Curve25519.Signing.PublicKey(rawRepresentation: Self.decode(jwk["x"] ?? ""))
            #expect(jwk["alg"] == "EdDSA" && body["strong"] as? Bool == false)
            return Data(#"{"id":71,"code":"AB3C","expiresIn":125}"#.utf8)
        case "/api/v2/pins/71":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let jwt = try #require(query?.first { $0.name == "deviceJWT" }?.value)
            let parts = jwt.components(separatedBy: ".")
            try #require(parts.count == 3)
            let signature = try Self.decode(parts[2])
            let header = try JSONDecoder().decode([String: String].self, from: Self.decode(parts[0]))
            let body = try #require(JSONSerialization.jsonObject(with: Self.decode(parts[1])) as? [String: Any])
            #expect(header["kid"] == kid && header["alg"] == "EdDSA")
            #expect(body["iss"] as? String == device && body["aud"] as? String == "plex.tv")
            #expect(key?.isValidSignature(signature, for: Data(parts.prefix(2).joined(separator: ".").utf8)) == true)
            polls += 1
            return Data((polls == 1 ? #"{"id":71}"# : #"{"id":71,"authToken":"grant-cloud"}"#).utf8)
        case "/api/v2/user":
            #expect(token == "grant-cloud")
            return Data(#"{"id":51,"username":"Owner","home":true}"#.utf8)
        case "/api/v2/home/users":
            #expect(token == "grant-cloud")
            return Data(#"<home><user id="51" title="Owner" protected="1"/><user id="52" title="Viewer"/></home>"#.utf8)
        case "/api/home/users/51/switch", "/api/home/users/52/switch":
            #expect(request.httpMethod == "POST" && token == "grant-cloud")
            let id = url.path.contains("51") ? 51 : 52
            if id == 51, url.query != "pin=0123" { throw PlaybackIssue.rejected }
            return Data("<user id=\"\(id)\" authenticationToken=\"grant-\(id)\"/>".utf8)
        case "/api/v2/resources":
            #expect(["grant-51", "grant-52"].contains(token))
            return Data(#"""
            [{"name":"A","owned":false,"provides":"server","clientIdentifier":"serverA","accessToken":"server-only",
             "connections":[{"uri":"http://unsecured.example","local":true},{"uri":"https://remote.example:32400","local":false},
             {"uri":"https://local.example:32400","local":true},{"uri":"https://malformed.example?leak=1"}]},
             {"name":"B","provides":"server","clientIdentifier":"b","connections":[{"uri":"https://ungranted.example"}]}]
            """#.utf8)
        case "/identity":
            #expect(token == nil)
            return Data("{\"MediaContainer\":{\"machineIdentifier\":\"\(machine)\"}}".utf8)
        case "/library/sections":
            #expect(token == "server-only")
            guard url.host() == "local.example" else { throw PlaybackIssue.rejected }
            return Data(#"{"MediaContainer":{"Directory":[{"key":"3","type":"movie","title":"Shared"}]}}"#.utf8)
        case "/library/sections/3/all":
            #expect(token == "server-only")
            return Data(#"{"MediaContainer":{"size":1,"totalSize":1,"Metadata":[{"ratingKey":"42","type":"movie","title":"Film"}]}}"#.utf8)
        default: throw PlaybackIssue.invalidAddress
        }
    }
}

private func storesPairingInput(_ account: Account) throws -> Bool {
    let data = try JSONEncoder().encode(account)
    var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var link = try #require(fields["plexLink"] as? [String: Any])
    // Either UUID can contain the four PIN digits. Verify just those two
    // values separately so even a PIN embedded in another field is caught.
    let id = fields.removeValue(forKey: "id") as? String
    let device = link.removeValue(forKey: "device") as? String
    try #require(id == account.id.uuidString)
    try #require(device == account.plexLink?.device.uuidString)
    fields["plexLink"] = link
    let saved = String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
    return saved.contains("grant-") || saved.contains("0123")
}

@Test func plexHomePairingDistinguishesIdentifiersFromSavedInputs() throws {
    let id = try #require(UUID(uuidString: "01230000-0000-4000-8000-000000000001"))
    let device = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000123"))
    var account = try Account(source: .plex, address: "https://example.invalid", secret: "server-only", id: id)
    account.plexLink = PlexPairing.Link(serverID: "serverA", device: device)
    #expect(try !storesPairingInput(account))
    account.name = "Viewer 0123"
    #expect(try storesPairingInput(account))
    account.name = nil
    account.plexLink = PlexPairing.Link(serverID: "grant-51", device: device)
    #expect(try storesPairingInput(account))
}

@Test func plexHomePairingVerifiesDeviceServerAndProfile() async throws {
    let fixture = PairingFixture()
    let flow = PlexPairing { try await fixture.handle($0) }
    let code = try await flow.code()
    #expect(try await flow.profiles(after: code) == nil)
    let profiles = try #require(try await flow.profiles(after: code))
    try #require(profiles.count == 2)
    await #expect(throws: PlaybackIssue.rejected) { try await flow.servers(for: profiles[0]) }
    await #expect(throws: PlaybackIssue.rejected) { try await flow.servers(for: profiles[0], pin: "1234") }
    let choices = try await flow.servers(for: profiles[0], pin: "0123")
    #expect(choices.compactMap { $0.url.host() } == ["local.example", "remote.example"])
    #expect(choices.allSatisfy { $0.shared })
    let local = try await flow.login(choices[0], profile: nil)
    let remote = try await flow.login(choices[1], profile: nil, previous: local)
    #expect(local.id == remote.id && remote.canRenew(with: local))
    let shelf = try await PlexServer(local) { try await fixture.handle($0) }.library()
    #expect(shelf.films.first?.id == local.mediaID("42"))
    let denied = PlexServer(remote) { try await fixture.handle($0) }
    await #expect(throws: PlaybackIssue.rejected) { try await denied.library() }
    let other = try await flow.servers(for: profiles[1])[0]
    await #expect(throws: PlaybackIssue.rejected) { try await flow.login(other, profile: nil, previous: local) }
    let viewer = try await flow.login(other, profile: nil)
    #expect(viewer.isOtherPlexProfile(of: remote) && viewer.id != local.id)
    for account in [local, remote, viewer] {
        #expect(try !storesPairingInput(account))
    }
    await fixture.replaceMachine()
    await #expect(throws: PlaybackIssue.rejected) { try await flow.login(choices[0], profile: nil) }
}

private func plexAccount(url: String, token: String = "server-only") throws -> Account {
    var account = try Account(source: .plex, address: url, username: "Fixture", secret: token, userID: "99")
    account.plexLink = PlexPairing.Link(serverID: "machine", device: UUID())
    return account
}

@Test func plexRejectsDuplicatePagesAndForeignParts() async throws {
    let account = try plexAccount(url: "https://example.invalid")
    let client = PlexServer(account) { request in
        switch request.url?.path {
        case "/library/sections":
            return Data(#"{"MediaContainer":{"Directory":[{"key":"1","title":"A","type":"movie"}]}}"#.utf8)
        case "/library/sections/1/all":
            return Data(#"{"MediaContainer":{"size":1,"totalSize":2,"Metadata":[{"ratingKey":"1","type":"movie","title":"A"}]}}"#.utf8)
        case "/library/metadata/1":
            return Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"1","type":"movie","title":"A","Media":[{"id":21,"Part":[{"key":"https://foreign.example/file.mp4"}]}]}]}}"#.utf8)
        default: throw PlaybackIssue.invalidAddress
        }
    }
    await #expect(throws: PlaybackIssue.invalidData) { try await client.library() }
    await #expect(throws: PlaybackIssue.unsupported) { try await Jellyfin(account).library() }
    let film = Film(id: account.mediaID("1"), itemID: "1", title: "A", series: nil, seriesID: nil, episode: nil,
                    overview: "", position: 0, duration: 0, imageID: nil, year: nil)
    await #expect(throws: PlaybackIssue.unsupported) {
        try await client.prepare(film, audio: nil, captions: nil, mediaSource: nil, preferredSource: nil,
                                 enableMPV: true, forcedOnly: false, preferences: nil)
    }
}

private let ports = (ProcessInfo.processInfo.environment["KATER_PLEX_PORTS"] ?? "").split(separator: ",").compactMap { UInt16($0) }

@Test(.enabled(if: ports.count == 2)) @MainActor
func plexDirectPlaybackAndTimeline() async throws {
    var identities = Set<String>()
    for (index, port) in ports.enumerated() {
        let account = try plexAccount(url: "http://127.0.0.1:\(port)", token: "server-\(index)")
        let server = PlexServer(account)
        let shelf = try await server.library()
        #expect(shelf.films.count == 2)
        #expect(shelf.metadata?["77"]?.providerIDs?["imdb"] == "tt1234567")
        let episode = try #require(shelf.films.first { $0.isEpisode })
        #expect(episode.episode == "S1 E2" && episode.seriesID == "77")
        #expect(shelf.resumeIDs == [episode.id])
        #expect(shelf.membership?["2"] == Set(["77", "42"]))
        identities.insert(episode.id)
        let journal = ProgressJournal(account: account, vault: nil)
        let start = try await journal.startingPosition(episode.itemID)
        #expect(start == 7.5)
        let ticket = try await Jellyfin(account).prepare(episode, policy: .whenNeeded, enableMPV: true)
        #expect(ticket.url.host() == "127.0.0.1" && ticket.url.port != Int(port) && ticket.url.query == nil)
        #expect(!ticket.url.absoluteString.contains(account.secret))
        #expect(ticket.direct && ticket.engine == .avPlayer && ticket.audioIndex == 1)
        #expect(ticket.versions.count == 2 && ticket.supportsMPV)
        #expect(ticket.serverMarkers?.map(\.kind) == ["Intro"] && ticket.serverMarkers?.first?.end == 6)
        #expect(ticket.serverScenes?.chapter(at: 7)?.name == "Scene")
        await #expect(throws: PlaybackIssue.directRequired) {
            try await Jellyfin(account).prepare(episode, policy: .whenNeeded, maxBitrate: 1, enableMPV: true)
        }
        let mkv = try await Jellyfin(account).prepare(episode, mediaSource: "23", enableMPV: true)
        #expect(mkv.engine == .mpv && mkv.direct)
        let asset = AVURLAsset(url: ticket.url)
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.isMuted = true
        defer { player.pause(); player.replaceCurrentItem(with: nil) }
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - 40) < 0.1)
        await player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        let deadline = ContinuousClock.now + .seconds(18)
        while player.currentTime().seconds < start + 0.2 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        try #require(player.currentTime().seconds >= start + 0.2 && player.timeControlStatus == .playing)
        journal.submit(.play, ticket: ticket, seconds: start, paused: false)
        await journal.flush()
        await player.seek(to: CMTime(seconds: 32, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.pause()
        #expect(abs(player.currentTime().seconds - 32) < 1)
        journal.submit(.stop, ticket: ticket, seconds: 32, paused: true)
        await journal.flush()
        #expect(!journal.networkFailed && journal.positions.isEmpty)
        #expect(try await server.watchState("42").seconds == 32)
        try await server.mark(episode, played: true)
        try await server.mark(episode, played: false)
        withExtendedLifetime(mkv) {}
    }
    #expect(identities.count == 2)
}

private actor PlexResumeFixture {
    var paths = [String]()
    func respond(_ request: URLRequest) throws -> Data {
        guard let url = request.url else { throw PlaybackIssue.invalidAddress }
        paths.append(url.path)
        switch url.path {
        case "/library/metadata/42":
            return Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"42","type":"episode","title":"One","viewCount":1,"lastViewedAt":1710000000}]}}"#.utf8)
        case "/hubs":
            #expect(url.query?.contains("count=50") == true)
            return Data(#"{"MediaContainer":{"Hub":[{"hubIdentifier":"home.continue","Metadata":[{"ratingKey":"43","title":"Two","type":"episode","viewOffset":34567}]},{"hubIdentifier":"home.ondeck","Metadata":[{"ratingKey":"43","title":"Two","type":"episode","viewOffset":0}]}]}}"#.utf8)
        default: throw PlaybackIssue.invalidAddress
        }
    }
}

@Test func plexProgressIsBoundedAndScoped() async throws {
    let source = try plexAccount(url: "https://example.invalid")
    let fixture = PlexResumeFixture()
    let server = PlexServer(source) { try await fixture.respond($0) }
    var shelf = Shelf()
    shelf.films = (42...43).map { number in
        Film(id: source.mediaID(String(number)), itemID: String(number), title: "Test", series: "Series",
             seriesID: "8", episode: "S1 E\(number - 41)", overview: "", position: number == 42 ? 6 : 0,
             duration: 1800, imageID: nil, year: nil, seasonNumber: 1, episodeNumber: number - 41)
    }
    shelf.resumeIDs = [shelf.films[0].id]
    var before = shelf
    let stopped = try #require(try await server.resumeChanges(for: shelf, stopped: "42"))
    #expect(await fixture.paths == ["/library/metadata/42"])
    let overwritten = shelf.applyPlexResume(stopped, protecting: ["42"])
    #expect(!overwritten)
    #expect(shelf.films[0].position == 6)
    let updated = shelf.applyPlexResume(stopped, protecting: [])
    #expect(updated)
    var full = shelf
    full.keepPlexProgress(from: before, protecting: ["42"])
    #expect(full.films[0].position == 6 && full.resumeIDs == before.resumeIDs)
    full.films.removeFirst()
    full.keepPlexProgress(from: before, protecting: ["42"])
    #expect(full.films.count == 1 && full.resumeIDs.isEmpty)
    #expect(shelf.resumeIDs.isEmpty && shelf.films[0].played == true)
    let repeated = shelf.applyPlexResume(stopped, protecting: [])
    #expect(!repeated)
    let catalogue = Catalogue(shelf.films)
    #expect(catalogue.title(for: shelf.films[0])?.suggested.itemID == "43")
    let updates = try #require(try await server.resumeChanges(for: before))
    #expect(await fixture.paths == ["/library/metadata/42", "/hubs", "/library/metadata/42"])
    let synced = before.applyPlexResume(updates, protecting: [])
    #expect(synced)
    #expect(before.resumeIDs == [source.mediaID("43")])
    #expect(before.films[1].position == 34.567)
    let other = try plexAccount(url: "https://example.invalid")
    var isolated = shelf
    isolated.films[0] = Film(id: other.mediaID("42"), itemID: "42", title: "Test", series: nil, seriesID: nil,
                             episode: nil, overview: "", position: 0, duration: 1800, imageID: nil, year: nil)
    isolated.keepPlexProgress(from: before, protecting: ["42"])
    #expect(isolated.films[0].position == 0)
    let foreign = PlexServer(other) { _ in throw PlaybackIssue.invalidData }
    #expect(try await foreign.resumeChanges(for: shelf, stopped: "42") == nil)
    #expect(try await server.resumeChanges(for: shelf, now: shelf.updated.addingTimeInterval(14400)) == nil)
    let unsupported = PlexServer(source) { _ in throw PlaybackIssue.missing }
    #expect(try await unsupported.resumeChanges(for: shelf) == nil)
    let denied = PlexServer(source) { _ in throw PlaybackIssue.rejected }
    await #expect(throws: PlaybackIssue.rejected) { try await denied.resumeChanges(for: shelf) }
}

@Test func plexRelaysSingleRecordingsWithRecognizedExtensionsOnly() async throws {
    let account = try plexAccount(url: "https://example.invalid")
    let film = Film(id: account.mediaID("1"), itemID: "1", title: "Test", series: nil, seriesID: nil,
                    episode: nil, overview: "", position: 0, duration: 0, imageID: nil, year: nil)
    func prepare(_ ext: String, enabled: Bool = true) async throws -> Ticket {
        let client = PlexServer(account) { request in
            #expect(request.url?.path == "/library/metadata/1")
            return Data("""
            {"MediaContainer":{"Metadata":[{"ratingKey":"1","type":"movie","title":"Test",
            "Media":[{"id":21,"container":"mpegts","Part":[{"key":"/library/parts/5/7/file.\(ext)",
            "size":12345,"Stream":[{"streamType":1,"index":0,"codec":"mpeg2video"},
            {"streamType":2,"index":1,"codec":"mp2"}]}]}]}]}}
            """.utf8)
        }
        return try await client.prepare(film, audio: 1, captions: nil, mediaSource: nil, preferredSource: nil,
                                        enableMPV: enabled, forcedOnly: false, preferences: nil)
    }
    let ticket = try await prepare("ts")
    #expect(ticket.engine == .mpv && ticket.direct && ticket.audioIndex == 1)
    #expect(ticket.url.host() == "127.0.0.1" && ticket.url.pathExtension == "ts" && ticket.url.query == nil)
    await #expect(throws: PlaybackIssue.directRequired) { try await prepare("ts", enabled: false) }
    for ext in ["m3u8", "ts?other", "ts/other"] {
        await #expect(throws: PlaybackIssue.unsupported) { try await prepare(ext) }
    }
}
