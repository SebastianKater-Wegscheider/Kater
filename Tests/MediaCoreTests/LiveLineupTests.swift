import Foundation
import Testing
@testable import MediaCore

private func liveFixture(_ lines: [(String, String)]) throws -> [Channel] {
    let source = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let playlist = lines.enumerated().map { i, line in
        "#EXTINF:-1 group-title=\"\(line.0)\",\(line.1)\n/\(i).ts\n"
    }.joined()
    return try IPTV(source).parse(Data(("#EXTM3U\n" + playlist).utf8)).channels
}

@Test func channelSwipesRespectThePictureEdgesAndRequireAVerticalStroke() {
    for width in [320.0, 1024.0] {
        let middle = width / 2
        #expect(ChannelSwipe(startX: middle, width: width, horizontal: 12, vertical: -48) == .next)
        #expect(ChannelSwipe(startX: middle, width: width, horizontal: -18, vertical: 300) == .previous)
        #expect(ChannelSwipe(startX: middle, width: width, horizontal: 0, vertical: 47) == nil)
        #expect(ChannelSwipe(startX: middle, width: width, horizontal: -80, vertical: -96) == nil)
        for edge in [0.19, 0.81] {
            #expect(ChannelSwipe(startX: edge * width, width: width, horizontal: 20, vertical: -120) == nil)
        }
    }
    #expect(ChannelSwipe(startX: 0, width: 0, horizontal: 0, vertical: -100) == nil)
}

@Test func dividersBecomeScopedHeadingsAndNeverEnterTheZapOrder() async throws {
    let input = try liveFixture([("Sports", "### League HD/4K ###"), ("News", "News #1"),
        ("Sports", "Field 1"), ("Sports", "Sport #3"), ("Sports", "### Unbalanced")])
    let index = StationIndex(input)
    #expect(index.headings == [input[2].id: "League HD/4K"])
    #expect(index[input[0].id] == nil)
    #expect(index.channels.count == 4)
    #expect(index.liveGroups.count == 2)
    #expect(try await index.findChannels("League").isEmpty)
    #expect(ChannelOrder(index.channels).neighbour(of: input[4].id, forward: true) == input[1].id)
    var settings = LivePreferences()
    settings.original = true
    let restored = StationIndex(input, preferences: settings)
    #expect(restored.channels == input)
    #expect(restored.headings.isEmpty)
    #expect(restored[input[0].id]?.url == input[0].url)
}

@Test func restoredIndexKeepsQualityAndSearchAlignedAfterFiltering() async throws {
    let a = try liveFixture([("Hidden", "Field HD"), ("Local", "### Evening ###"),
                             ("Local", "Café ᴴᴰ"), ("Local", "Café 4K"), ("Local", "Ｆｉｅｌｄ")])
    let b = try liveFixture([("Local", "Café SD")])
    var shelf = Shelf()
    shelf.channels = a + [a[2]] + b
    let now = Date()
    shelf.channels[3].programmes = [Programme(title: "Résumé", start: now, end: now.addingTimeInterval(900))]
    let key = Data(repeating: 47, count: 32)
    let restored = try Vault.open(Vault.seal(shelf, key: key), key: key)
    var preferences = LivePreferences()
    preferences.organisation.hidden = [LiveGroup.key(a[0])]
    preferences.organisation.combine = true
    preferences.organisation.preferred = .ultraHD
    let index = StationIndex(restored.channels, preferences: preferences)
    #expect(index.lineup.map(\.id) == [a[3].id, a[4].id, b[0].id])
    #expect(index.headings[a[3].id] == "Evening")
    #expect(index.versions(of: a[3]).map(\.id) == [a[2].id, a[3].id])
    #expect(index.versions(of: b[0]).isEmpty)
    #expect(index.label(for: a[4]).title == a[4].name)
    #expect(try await index.findChannels("field") == [a[4]])
    #expect(try await index.findChannels("cafe hd") == [a[2]])
    #expect(index.stations(favourites: [a[0].id, a[2].id]) == [a[2]])
    let results = try await index.search("resume", now: now)
    #expect(results.map(\.id) == [a[3].id])
}

@Test func sameGroupNameStaysSeparateAcrossSourcesAndPreferencesAreScoped() throws {
    let a = try liveFixture([("Sport", "Match 1"), ("Local", "News")])
    let b = try liveFixture([("Sport", "Match 1")])
    let index = StationIndex(a + b)
    #expect(index.liveGroups.map(\.raw) == ["Sport", "Local", "Sport"])
    let group = index.liveGroups[0]
    let other = index.liveGroups[2]
    #expect(group.id != other.id)
    #expect(index.liveChannels(in: group.id, favourites: [], recent: []) == [a[0]])
    var settings = LivePreferences()
    settings.scope = other.id
    settings.pinned = [group.id, other.id]
    settings.positions = [group.id: a[0].id, other.id: b[0].id]
    settings.visited(a[0].id)
    settings.visited(b[0].id)
    settings.visited(a[0].id)
    #expect(index.liveChannels(in: LivePreferences.recent, favourites: [], recent: settings.recentIDs) == [a[0], b[0]])
    let pruned = settings.restricted(to: [try #require(group.source)])
    #expect(pruned.pinned == [group.id])
    #expect(pruned.positions == [group.id: a[0].id])
    #expect(pruned.scope.isEmpty && pruned.recentIDs == [a[0].id])
    #expect(pruned.visits == [a[0].id: 2])
}

@Test(arguments: [Source.xtream, .playlist])
func editingTheSameLiveAccountKeepsItsScopedPreferences(_ source: Source) throws {
    let profile = UUID()
    let address = "https://example.invalid/live"
    let username = source == .xtream ? "viewer" : ""
    let old = try Account(source: source, address: address, username: username, profileID: profile)
    let input = try Account(source: source, address: address, guide: "https://example.invalid/guide.xml",
        username: username, secret: "corrected", profileID: profile, name: "Summit")
    let edited = try input.retainingLiveIdentity(of: old)
    #expect(edited.id == old.id)
    #expect(edited.scope.connectionID == old.scope.connectionID)
    #expect(edited.name == input.name && edited.guide == input.guide)
    #expect(edited.secret == input.secret)

    let second = UUID()
    let channel = old.mediaID("alpine")
    let group = old.mediaID("travel")
    var state = LivePreferences()
    state.scope = group
    state.pinned = [group, second.uuidString + "/films"]
    state.positions[group] = channel
    state.organisation.aliases[group] = "Travel highlights"
    state.visited(channel)
    state.setAudioDelay(200, for: channel)
    #expect(state.restricted(to: [edited.id, second]) == state)
}

@Test(arguments: [Source.xtream, .playlist])
func liveEditsRejectAReusedConnectionIDForADifferentAccount(_ source: Source) throws {
    let profile = UUID()
    let url = "https://example.invalid/live"
    let old = try Account(source: source, address: url, username: source == .xtream ? "viewer" : "", profileID: profile)
    let changed = try Account(source: source, address: source == .xtream ? url : "https://example.invalid/another",
        username: source == .xtream ? "other" : "", id: old.scope.connectionID, profileID: profile)
    #expect(changed.id == old.id)
    #expect(throws: PlaybackIssue.rejected) { try changed.retainingLiveIdentity(of: old) }
    #expect(try old.retainingLiveIdentity(of: old) == old)
}

@Test func addingOrChangingALiveAccountKeepsIdentitiesSeparate() throws {
    let url = "https://example.invalid/live"
    let old = try Account(source: .xtream, address: url, username: "viewer")
    #expect(try old.retainingLiveIdentity(of: nil) == old)
    for other in try [
        Account(source: .xtream, address: url, username: "other"),
        Account(source: .xtream, address: "https://example.invalid/other", username: "viewer"),
        Account(source: .xtream, address: url, username: "viewer", profileID: UUID()),
        Account(source: .playlist, address: url, username: "viewer"),
    ] {
        #expect(try other.retainingLiveIdentity(of: old) == other)
    }
    let server = try Account(source: .jellyfin, address: url, userID: "one")
    let newLogin = try Account(source: .jellyfin, address: url, userID: "one")
    #expect(server.canRenew(with: newLogin))
    #expect(try newLogin.retainingLiveIdentity(of: server) == newLogin)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func encryptedLiveSettingsSurviveRelaunchWithoutEmbeddingTheGuide() async throws {
    let service = "test.live." + UUID().uuidString
    let vault = Vault(service: service)
    var state = LivePreferences()
    state.pinned = ["Private station"]
    state.visited("sample")
    state.setAudioDelay(150, for: "sample")
    try await vault.saveLivePreferences(state)
    let fresh = Vault(service: service)
    #expect(try await fresh.livePreferences() == state)
    let url = URL.applicationSupportDirectory.appending(component: service).appending(component: "live.v1")
    let bytes = try Data(contentsOf: url)
    #expect(bytes.range(of: Data("Private station".utf8)) == nil)
    try await vault.saveLivePreferences(.init())
    #expect(try await fresh.livePreferences() == LivePreferences())
    #expect(!FileManager.default.fileExists(atPath: url.path))
    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
}

@Test func providerPrefixesAreScopedAndCustomOrderAndHidingAreReversible() async throws {
    let a = try liveFixture([("DE| Sport HD/4K", "Field HD"), ("DE| News", "News"),
        ("4K| 24/7 ᵁᴴᴰ", "Loop"), ("4K| Nature", "World"), ("Music HD/4K", "Radio")])
    let b = try liveFixture([("DE| News", "News")])
    let index = StationIndex(a + b)
    let sections = LiveGroup.sections(index.visibleGroups, folders: true)
    #expect(sections.map(\.prefix) == ["DE", "4K", nil, nil])
    #expect(sections[1].groups[0].path?.leaf == "24/7 ᵁᴴᴰ")
    #expect(index.matchingGroups("UHD") == ["4K| 24/7 ᵁᴴᴰ"])
    #expect(index.liveGroups[2].matches("uhd 4k"))
    let hidden = index.liveGroups[1], last = index.liveGroups[4]
    var preferences = LivePreferences()
    preferences.organisation.hidden.insert(hidden.id)
    preferences.organisation.aliases[last.id] = "Concerts"
    preferences.organisation.move(last.id, to: 0, in: index.liveGroups)
    let restored = try JSONDecoder().decode(LivePreferences.self, from: JSONEncoder().encode(preferences))
    let custom = StationIndex(a + b, preferences: restored)
    #expect(custom.visibleGroups.first?.id == last.id)
    #expect(custom.liveGroups.count == 6 && custom.visibleGroups.count == 5)
    #expect(custom[a[1].id] == nil)
    #expect(try await custom.findChannels("news") == b)
    #expect(try await custom.findChannels("concert") == [a[4]])
    preferences.original = true
    let original = StationIndex(a + b, preferences: preferences)
    #expect(original.channels == a + b)
    #expect(original.liveGroups == index.liveGroups)
}

@Test func qualitySelectionKeepsOriginalStreamsAndNeverCombinesAmbiguousStations() async throws {
    let a = try liveFixture([("DE| League HD/4K", "Field 1 ᴴᴰ"), ("DE| League HD/4K", "Field 1 [4K]"),
        ("DE| League HD/4K", "Field 10 HD"), ("DE| League HD/4K", "Field 2 HD"),
        ("DE| League HD/4K", "Field 2 HD"), ("DE| League HD/4K", "Field 2 UHD"),
        ("DE| League HD/4K", "Field 1 +1 HD"), ("Other", "Field 1 SD")])
    var options = LivePreferences()
    options.organisation.combine = true
    options.organisation.preferred = .ultraHD
    let index = StationIndex(a, preferences: options)
    #expect(index.lineup == Array(a.dropFirst()))
    #expect(index.versions(of: a[0]) == Array(a.prefix(2)))
    #expect(index.label(for: a[0]).quality == .hd)
    #expect(index.versions(of: a[3]).isEmpty)
    #expect(index.versions(of: a[6]).isEmpty)
    #expect(StationLabel("Network (Full HD)").quality == .fullHD)
    #expect(StationLabel("HD Network").quality == nil)
    #expect(StationLabel("Field UHD 3840P").title == "Field")
    #expect(try await index.findChannels("de league 1 uhd") == [a[1]])
    let hits = try await index.liveSearch("Field 1 hd", scope: index.liveGroups[0].id,
        preferences: options, favourites: [], now: .now)
    #expect(hits.stations.contains(a[0]) && !hits.stations.contains(a[2]) && !hits.stations.contains(a[1]))
    let family = try #require(index.family(of: a[1]))
    options.organisation.overrides[family] = a[0].id
    let alternative = StationIndex(a, preferences: options)
    #expect(alternative.lineup.first == a[0])
    #expect(alternative[a[1].id] == a[1])
    #expect(StationIndex(Array(a.dropFirst()), preferences: options).lineup.first == a[1])
}

@Test func channelAndProgrammeSearchHonoursScopeFavouritesFrequencyAndFutureListings() async throws {
    let now = Date()
    var input = try liveFixture([("Local", "Metro 1"), ("Local", "Metro 2"), ("World", "Metro 3"), ("World", "Field")])
    input[3].programmes = [
        Programme(title: "Metro past", start: now.addingTimeInterval(-120), end: now),
        Programme(title: "Metro final", start: now.addingTimeInterval(60), end: now.addingTimeInterval(600)),
    ]
    var settings = LivePreferences()
    settings.visited(input[2].id)
    let index = StationIndex(input)
    let hits = try await index.liveSearch("metro", scope: "", preferences: settings, favourites: [input[1].id], now: now)
    #expect(hits.stations.map(\.name) == ["Metro 2", "Metro 3", "Metro 1", "Field"])
    #expect(hits.programmes[input[3].id]?.title == "Metro final")
    let local = try await index.liveSearch("metro", scope: index.liveGroups[0].id, preferences: settings, favourites: [], now: now)
    #expect(local.stations.map(\.name) == ["Metro 1", "Metro 2"])
    #expect(local.programmes.isEmpty)
    #expect(try await index.liveSearch("World", scope: "", preferences: settings, favourites: [], now: now).groups.count == 1)
}

@Test func numericLookupIgnoresResolutionAndAcceptsSpelledOutQuality() async throws {
    let source = try liveFixture([("DE| 4K", "Field 1 4K"), ("DE| 4K", "Field 4 4K"),
        ("DE| 4K", "Field 40 FHD"), ("DE| 4K", "Field News 4K")])
    let index = StationIndex(source)
    #expect(try await index.findChannels("field 4") == [source[1]])
    #expect(try await index.findChannels("field 40 full hd") == [source[2]])
    #expect(try await index.findChannels("field UHD") == [source[0], source[1], source[3]])
}

@Test func numericGroupAliasesKeepSourceAndStationNumbersSeparate() async throws {
    let a = try liveFixture([("Sports", "Evening HD"), ("Sports", "Morning 4K"), ("Sports", "Field 20 HD"),
                             ("Specials", "Evening HD"), ("Cinema", "Late HD")])
    let b = try liveFixture([("Sports", "Evening HD")])
    var preferences = LivePreferences()
    let sports = LiveGroup.key(a[0])
    preferences.organisation.aliases = [
        sports: "Arena 2", LiveGroup.key(a[3]): "Aréna ２０", LiveGroup.key(a[4]): "Cinema 4K",
    ]
    let index = StationIndex(a + b, preferences: preferences)
    let result = try await index.liveSearch("Arena 2", scope: sports, preferences: preferences, favourites: [], now: .now)
    #expect(result.stations == [a[0], a[1]])
    #expect(try await index.findChannels("arena 2 hd") == [a[0]])
    #expect(try await index.findChannels("arena 2 uhd") == [a[1]])
    #expect(try await index.findChannels("arena 20") == [a[2], a[3]])
    #expect(try await index.findChannels("4").isEmpty)
    #expect(try await index.findChannels("evening 2") == [a[0]])
    preferences.original = true
    let original = StationIndex(a + b, preferences: preferences)
    #expect(try await original.findChannels("arena 2").isEmpty)
    #expect(try await original.findChannels("sports evening") == [a[0], b[0]])
}

@Test func build38LivePreferencesDecodeWithDefaultOrganisation() throws {
    let data = Data("""
        {"scope":"favourites","positions":{},"pinned":[],"recentIDs":["sample"],"visits":{"sample":1},"original":false}
        """.utf8)
    let restored = try JSONDecoder().decode(LivePreferences.self, from: data)
    #expect(restored.scope == LivePreferences.favourites)
    #expect(restored.recentIDs == ["sample"])
    #expect(restored.audioDelay(for: "sample") == 0)
    #expect(restored.organisation == LiveOrganisation())
}

@Test func redundantHeadingsRespectGroupBoundaries() throws {
    let channels = try liveFixture([("DE| League HD/4K", "Field 1"), ("News", "Metro")])
    let league = LiveGroup(channels[0])
    #expect(league.distinctHeading("League HD/4K") == nil)
    #expect(league.distinctHeading("de| League HD/4K") == nil)
    #expect(league.distinctHeading("Cup matches") == "Cup matches")
    #expect(LiveGroup(channels[1]).distinctHeading("NEWS") == nil)
    #expect(LiveGroup(channels[1]).distinctHeading("Regional news") == "Regional news")
}
