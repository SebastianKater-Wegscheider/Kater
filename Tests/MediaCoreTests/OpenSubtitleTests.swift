import Foundation
@testable import MediaCore
import Testing

private let fixtureHash = "d88e4904ba7ce987"
private let storageEnabled = ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"

private actor SubtitleFixture {
    enum Mode { case exact, ambiguous, partial, translated, badHost, badLink, quota, wrongLanguage, stalled, invalidCaption }
    var mode = Mode.exact
    var downloads = 0
    var logouts = 0
    var searches = 0
    var hashes = 0
    var hash = fixtureHash
    var blocked: CheckedContinuation<Void, Never>?

    func set(_ value: Mode) { mode = value }
    func replaceEdition() { hash = "eeeeeeeeeeeeeeee" }
    func fingerprint() -> String { hashes += 1; return hash }
    func resume() { blocked?.resume(); blocked = nil }

    func handle(_ request: URLRequest) async throws -> Data {
        let url = try #require(request.url)
        #expect(url.scheme == "https")
        #expect(!url.absoluteString.contains("synthetic-key") && !url.absoluteString.contains("secret"))
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Kater v") == true)
        let auth = request.value(forHTTPHeaderField: "Authorization")
        let key = request.value(forHTTPHeaderField: "Api-Key")
        if url.host() == "www.opensubtitles.com" {
            #expect(key == nil && auth == nil && request.httpMethod == "GET")
            if mode == .stalled { await withCheckedContinuation { blocked = $0 } }
            return Data((mode == .invalidCaption ? "<html>error</html>" :
                "1\r\n00:00:03,200 --> 00:00:06,600\r\n<i>Private subtitle</i>\r\n").utf8)
        }
        #expect(key == "synthetic-key")
        if auth != nil {
            #expect(auth == "Bearer synthetic-session" && url.host() == "vip-api.opensubtitles.com")
        } else { #expect(url.host() == "api.opensubtitles.com") }
        switch url.path {
        case "/api/v1/login":
            #expect(request.httpMethod == "POST")
            let body = try JSONDecoder().decode([String: String].self, from: request.httpBody ?? Data())
            #expect(body == ["username":"profile", "password":"fixture-secret"])
            let host = mode == .badHost ? "foreign.example" : "vip-api.opensubtitles.com"
            return Data("{\"token\":\"synthetic-session\",\"base_url\":\"\(host)\"}".utf8)
        case "/api/v1/logout":
            #expect(request.httpMethod == "DELETE")
            logouts += 1
            return Data()
        case "/api/v1/subtitles":
            searches += 1
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(items.map(\.name) == items.map(\.name).sorted())
            let params = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
            #expect(params["languages"] == "en")
            if params["query"] == nil {
                #expect(params == ["languages":"en", "moviehash":hash, "moviehash_match":"only"])
            } else {
                #expect(params["query"] == "reviewed title")
            }
            func row(_ id: Int, exact: Bool, lang: String, translated: Bool = false) -> [String: Any] {
                ["attributes": ["language":lang, "release":"Release \(id)", "moviehash_match":exact,
                    "machine_translated":translated, "files":[["file_id":id]]] as [String: Any]]
            }
            var matches = [row(80, exact: false, lang: "en"), row(81, exact: true, lang: "de")]
            if mode != .wrongLanguage { matches.append(row(82, exact: true, lang: "en", translated: mode == .translated)) }
            if mode == .ambiguous { matches.append(row(83, exact: true, lang: "en")) }
            return try JSONSerialization.data(withJSONObject: ["data":matches, "total_pages": mode == .partial ? 3 : 1])
        case "/api/v1/download":
            #expect(request.httpMethod == "POST")
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            #expect(body["sub_format"] as? String == "srt")
            #expect(body["file_id"] as? Int == 82)
            downloads += 1
            if mode == .quota { throw SubtitleIssue.quota }
            let host = mode == .badLink ? "opensubtitles.com.foreign.example" : "www.opensubtitles.com"
            return Data("{\"link\":\"https://\(host)/download/not-saved\",\"remaining\":4}".utf8)
        default: throw SubtitleIssue.invalid
        }
    }
}

func fixtureSubtitleTicket(_ url: URL, owner: UUID = UUID(), version: String = "version-1") -> Ticket {
    let film = Film(id: owner.uuidString + "/42", itemID: "42", title: "Do not send", series: nil, seriesID: nil,
                    episode: nil, overview: "", position: 0, duration: 100, imageID: nil, year: nil)
    return Ticket(item: film, url: url, session: UUID().uuidString, mediaSource: version, route: .direct,
                  audio: [], captions: [], audioIndex: nil, captionIndex: -1)
}

@Test func subtitleFingerprintMatchesReferenceAndRejectsShortData() async throws {
    let url = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let bytes = Data((0..<(251 * 2048)).map { UInt8($0 % 251) })
    try bytes.write(to: url)
    #expect(try await SubtitleEdition.fingerprint(for: fixtureSubtitleTicket(url)) == fixtureHash)
    try bytes.prefix(131071).write(to: url)
    await #expect(throws: PlaybackIssue.unsupported) { try await SubtitleEdition.fingerprint(for: fixtureSubtitleTicket(url)) }
}

@Test func subtitleServiceKeepsCredentialsOnApprovedHosts() async throws {
    let provider = SubtitleFixture()
    let client = OpenSubtitles { try await provider.handle($0) }
    let key = try SubtitleAccess(key: "synthetic-key", language: "EN")
    #expect(throws: SubtitleIssue.language) { try SubtitleAccess(key: "synthetic-key", language: "en,fr") }
    await provider.set(.badHost)
    await #expect(throws: SubtitleIssue.credentials) {
        try await client.login(key, username: "profile", password: "fixture-secret")
    }
    await provider.set(.exact)
    let access = try await client.login(key, username: "profile", password: "fixture-secret")
    let choices = try await client.search(access, hash: fixtureHash, title: "Reviewed Title", automatic: false)
    #expect(choices.map(\.id) == [82, 80])
    let first = try #require(choices.first)
    let result = try await client.download(first, using: access)
    #expect(result.0.preview.first?.text == "Private subtitle" && result.1 == 4)
    await provider.set(.badLink)
    await #expect(throws: SubtitleIssue.invalid) { try await client.download(first, using: access) }
    await provider.set(.invalidCaption)
    await #expect(throws: SubtitleIssue.invalid) { try await client.download(first, using: access) }
    await provider.set(.quota)
    await #expect(throws: SubtitleIssue.quota) { try await client.download(first, using: access) }
    try await client.logout(access)
    #expect(await provider.logouts == 1)
}

@Test func subtitleAutomationRequiresOneCompleteLanguageAndEditionMatch() async throws {
    let provider = SubtitleFixture()
    let client = OpenSubtitles { try await provider.handle($0) }
    let key = try SubtitleAccess(key: "synthetic-key", language: "en")
    for mode in [SubtitleFixture.Mode.ambiguous, .wrongLanguage, .partial, .translated] {
        await provider.set(mode)
        let options = try await client.search(key, hash: fixtureHash, title: "Ignored", automatic: true)
        #expect(OpenSubtitles.automatic(options, language: "en", hash: fixtureHash) == nil)
    }
    await provider.set(.exact)
    let options = try await client.search(key, hash: fixtureHash, title: "", automatic: true)
    #expect(OpenSubtitles.automatic(options, language: "en", hash: fixtureHash)?.id == 82)
    #expect(OpenSubtitles.automatic(options, language: "es", hash: fixtureHash) == nil)
    #expect(OpenSubtitles.automatic(options, language: "en", hash: "other") == nil)
    let manual = try await client.search(key, hash: nil, title: "Reviewed Title", automatic: false)
    #expect(manual.allSatisfy { !$0.exact })
    #expect(await provider.downloads == 0)
}

@MainActor
private func sessionTest(_ run: @MainActor (Vault, SubtitleFixture, SubtitleEdition, String) async throws -> Void) async throws {
    let name = "cloud.kater.subtitle.test-" + UUID().uuidString
    let vault = Vault(service: name)
    let ticket = fixtureSubtitleTicket(URL(fileURLWithPath: "/synthetic"))
    let edition = try #require(SubtitleEdition(ticket: ticket))
    let fixture = SubtitleFixture()
    let directory = URL.applicationSupportDirectory.appending(component: name)
    func cleanup() async {
        try? await vault.saveSubtitleAccess(nil)
        await vault.removeSubtitles(owner: edition.owner)
        try? FileManager.default.removeItem(at: directory)
    }
    do { try await run(vault, fixture, edition, name) }
    catch { await cleanup(); throw error }
    await cleanup()
}

@MainActor
private func makeSession(_ vault: Vault, _ provider: SubtitleFixture, _ edition: SubtitleEdition,
                         persistent: Bool = true, change: @escaping @MainActor (Bool) -> Void = { _ in }) -> SubtitleSession {
    SubtitleSession(edition: edition, vault: vault, persistent: persistent, direct: true,
                    client: OpenSubtitles { try await provider.handle($0) },
                    fingerprint: { await provider.fingerprint() }, change: change)
}

@Test(.enabled(if: storageEnabled)) @MainActor
func subtitlePreviewRemovalAndIndependentDelay() async throws {
    try await sessionTest { vault, provider, edition, name in
        var changes = [Bool]()
        let session = makeSession(vault, provider, edition) { changes.append($0) }
        session.begin(hasSelectedTrack: false)
        await session.waitForCompletion()
        #expect(await provider.hashes == 0)
        session.configure(key: "synthetic-key", username: "profile", password: "fixture-secret", language: "en", automatic: false)
        await session.waitForCompletion()
        #expect(session.signedIn && !session.automatic)
        session.search(title: "Reviewed Title")
        await session.waitForCompletion()
        let option = try #require(session.results.first)
        session.preview(option)
        await session.waitForCompletion()
        #expect(session.preview?.preview.first?.start == 3.2 && session.active == nil)
        #expect(session.remaining == 4)
        session.applyPreview()
        await session.waitForCompletion()
        #expect(session.active?.text(at: 4) == "Private subtitle")
        session.setDelay(15200)
        #expect(session.delay == 10000)
        session.setDelay(-300)
        await session.waitForCompletion()
        #expect(changes == [true])
        #expect(await provider.downloads == 1)
        let file = URL.applicationSupportDirectory.appending(component: name).appending(component: "captions-v1")
            .appending(component: edition.owner.uuidString).appending(component: edition.key)
        let bytes = try Data(contentsOf: file)
        #expect(bytes.range(of: Data("Private subtitle".utf8)) == nil)
        #expect(bytes.range(of: Data("synthetic-key".utf8)) == nil)
        session.close()
        let restored = makeSession(Vault(service: name), provider, edition)
        restored.begin(hasSelectedTrack: false)
        await restored.waitForCompletion()
        #expect(restored.active?.text(at: 4) == "Private subtitle" && restored.delay == -300)
        #expect(await provider.downloads == 1)
        restored.useBuiltIn()
        await restored.waitForCompletion()
        #expect(restored.active == nil && restored.saved != nil)
        let other = try #require(SubtitleEdition(ticket: fixtureSubtitleTicket(URL(fileURLWithPath: "/synthetic"),
                                                                               owner: edition.owner, version: "version-2")))
        #expect(try await vault.subtitle(other) == nil)
        restored.enableSaved()
        await restored.waitForCompletion()
        #expect(restored.active != nil)
        restored.unlink()
        await restored.waitForCompletion()
        #expect(try await !vault.hasSubtitleAccess())
        #expect(await provider.logouts == 1)
        #expect(restored.active != nil)
        restored.remove()
        await restored.waitForCompletion()
        #expect(restored.active == nil && restored.saved == nil)
        let state = try await vault.subtitle(edition)
        #expect(state?.removed == true && state?.track == nil)
        await vault.removeSubtitles(owner: edition.owner)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

@Test(.enabled(if: storageEnabled)) @MainActor
func subtitleAutomaticSelectionSkipsLocalTracksOtherSourcesAndRemovedFiles() async throws {
    try await sessionTest { vault, provider, edition, _ in
        let setup = makeSession(vault, provider, edition)
        setup.configure(key: "synthetic-key", username: "", password: "", language: "en", automatic: true)
        await setup.waitForCompletion()
        let local = makeSession(vault, provider, edition)
        local.begin(hasSelectedTrack: true)
        await local.waitForCompletion()
        let other = try #require(SubtitleEdition(ticket: fixtureSubtitleTicket(URL(fileURLWithPath: "/synthetic"))))
        let different = makeSession(vault, provider, other)
        different.begin(hasSelectedTrack: false)
        await different.waitForCompletion()
        let temporary = makeSession(vault, provider, edition, persistent: false)
        temporary.begin(hasSelectedTrack: false)
        await temporary.waitForCompletion()
        #expect(await provider.hashes == 0)
        let automatic = makeSession(vault, provider, edition)
        automatic.begin(hasSelectedTrack: false)
        await automatic.waitForCompletion()
        #expect(automatic.active?.text(at: 4) == "Private subtitle")
        #expect(await provider.downloads == 1)
        await provider.replaceEdition()
        let replaced = makeSession(vault, provider, edition)
        replaced.begin(hasSelectedTrack: false)
        await replaced.waitForCompletion()
        #expect(replaced.active == nil && replaced.message != nil)
        replaced.remove()
        await replaced.waitForCompletion()
        let reopen = makeSession(vault, provider, edition)
        reopen.begin(hasSelectedTrack: false)
        await reopen.waitForCompletion()
        #expect(reopen.active == nil && reopen.removed)
        #expect(await provider.searches == 1)
        #expect(await provider.downloads == 1)
    }
}

@Test(.enabled(if: storageEnabled)) @MainActor
func subtitleCancellationNeverPublishesALateDownload() async throws {
    try await sessionTest { vault, provider, edition, _ in
        var updates = 0
        let session = makeSession(vault, provider, edition) { _ in updates += 1 }
        session.configure(key: "synthetic-key", username: "", password: "", language: "en", automatic: true)
        await session.waitForCompletion()
        await provider.set(.stalled)
        session.begin(hasSelectedTrack: false)
        let deadline = ContinuousClock.now + .seconds(3)
        while await provider.blocked == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await provider.blocked != nil)
        session.close()
        await provider.resume()
        try await Task.sleep(for: .milliseconds(75))
        #expect(updates == 0 && session.active == nil)
        #expect(try await vault.subtitle(edition) == nil)
    }
}

@Test(.enabled(if: storageEnabled)) @MainActor
func subtitleAutomaticLanguageBelongsToOneSource() async throws {
    try await sessionTest { vault, provider, edition, _ in
        let original = makeSession(vault, provider, edition)
        original.configure(key: "synthetic-key", username: "", password: "", language: "en", automatic: true)
        await original.waitForCompletion()
        let other = try #require(SubtitleEdition(ticket: fixtureSubtitleTicket(URL(fileURLWithPath: "/other"))))
        let second = makeSession(vault, provider, other)
        second.begin(hasSelectedTrack: true)
        await second.waitForCompletion()
        second.configure(key: "", username: "", password: "", language: "fr", automatic: true)
        await second.waitForCompletion()
        #expect(second.language == "fr" && second.automatic)
        let replay = makeSession(vault, provider, edition)
        replay.begin(hasSelectedTrack: false)
        await replay.waitForCompletion()
        #expect(replay.language == "en" && replay.automatic && replay.active != nil)
        await vault.removeSubtitles(owner: other.owner)
        let access = try await vault.subtitleAccess()
        #expect(access?.automatic == [edition.owner: "en"])
    }
}

@Test(.enabled(if: storageEnabled)) @MainActor
func subtitleUpgradeIgnoresLegacyAccessAndKeepsSavedTracks() async throws {
    try await sessionTest { vault, provider, edition, _ in
        let legacy = makeSession(vault, provider, edition)
        legacy.configure(key: "synthetic-key", username: "profile", password: "fixture-secret", language: "en", automatic: true)
        await legacy.waitForCompletion()
        #expect(legacy.signedIn && legacy.automatic)

        let url = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let ticket = fixtureSubtitleTicket(url, owner: edition.owner)
        #expect(SubtitleEdition(ticket: ticket) == edition)
        // The nonexistent file would fail even before the first network call.
        let empty = try #require(SubtitleSession(ticket: ticket, vault: vault, persistent: true) { _ in })
        empty.begin(hasSelectedTrack: false)
        await empty.waitForCompletion()
        #expect(!empty.configured && !empty.automatic && empty.saved == nil && empty.message == nil)
        #expect(try await vault.hasSubtitleAccess())

        legacy.begin(hasSelectedTrack: false)
        await legacy.waitForCompletion()
        legacy.setDelay(-300)
        await legacy.waitForCompletion()
        try #require(legacy.active != nil)
        try await vault.disconnectSubtitles()
        #expect(try await !vault.hasSubtitleAccess())
        let media = Data((0..<(251 * 2048)).map { UInt8($0 % 251) })
        try media.write(to: url)
        let replay = try #require(SubtitleSession(ticket: ticket, vault: vault, persistent: true) { _ in })
        replay.begin(hasSelectedTrack: false)
        await replay.waitForCompletion()
        #expect(replay.active?.text(at: 4) == "Private subtitle" && replay.delay == -300)
        replay.useBuiltIn()
        #expect(replay.active == nil && replay.saved != nil)
        try Data(repeating: 0, count: 260000).write(to: url)
        replay.enableSaved()
        await replay.waitForCompletion()
        #expect(replay.active == nil && replay.message == SubtitleIssue.edition.localizedDescription)
        try media.write(to: url)
        replay.enableSaved()
        await replay.waitForCompletion()
        #expect(replay.active != nil && replay.delay == -300)
        replay.remove()
        await replay.waitForCompletion()
        #expect(try await vault.subtitle(edition)?.track == nil)
        #expect(await provider.downloads == 1)
        #expect(await provider.logouts == 0)
    }
}
