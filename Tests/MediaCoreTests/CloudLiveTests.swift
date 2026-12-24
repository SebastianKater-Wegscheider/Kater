import Foundation
import Testing
@testable import MediaCore

@Test func delayedLiveEditsSurvivePartialImportAndDuplicateDelivery() throws {
    let phone = try Account(source: .playlist, address: "https://example.invalid/lineup")
    let tv = try Account(source: .playlist, address: "https://example.invalid/lineup")
    let profile = CloudProfile(name: "Robin")
    let scope = try profile.sourceReference(phone)
    let playlist = Data("""
        #EXTM3U
        #EXTINF:-1 tvg-id="one" group-title="Sport",Field One
        1.ts
        #EXTINF:-1 tvg-id="two" group-title="Local",City News
        2.ts
        """.utf8)
    var here = Shelf()
    here.channels = try IPTV(phone).parse(playlist).channels
    var there = Shelf()
    there.channels = try IPTV(tv).parse(playlist).channels
    let a = here.channels.map(LiveGroup.key)
    let b = there.channels.map(LiveGroup.key)
    try #require(a.count == 2 && b.count == 2 && a != b)

    func snapshot(_ account: Account, _ shelf: Shelf, _ prefs: LivePreferences,
        _ remote: CloudProfile, _ link: CloudLink) -> CloudSnapshot {
        var result = CloudSnapshot()
        result.sources([account], profile: remote, link: link)
        result.readLive(scope: scope, account: account, shelf: shelf, live: prefs, profile: remote)
        return result
    }

    var left = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: [.sources])
    var right = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: [.sources])
    var local = LivePreferences()
    local.pinned = [a[0]]
    local.organisation.aliases[a[0]] = "Matches"
    local.organisation.order = a
    here.favourites = [here.channels[0].id]
    let first = try CloudPlan(local: snapshot(phone, here, local, profile, left),
                              remote: profile, link: left, device: .phone)
    left.acknowledged = first.applied
    var peer = LivePreferences()
    let initial = snapshot(tv, there, peer, first.result, right)
    let join = try CloudPlan(local: initial, remote: first.result, link: right, device: .tv)
    join.applyLive(snapshot: initial, scope: scope, stars: &there.favourites, live: &peer)
    right.acknowledged = join.applied
    #expect(there.favourites == [there.channels[0].id])
    #expect(peer.organisation.order == b && peer.pinned == [b[0]])

    // The phone changes two stars and clears a label. The TV edits different fields offline.
    here.favourites = [here.channels[1].id]
    local.organisation.aliases[a[0]] = nil
    local.organisation.order.reverse()
    let changed = try CloudPlan(local: snapshot(phone, here, local, first.result, left),
                                remote: first.result, link: left, device: .phone)
    #expect(changed.uploads.filter { $0.kind == .star }.count == 2)
    left.acknowledged.merge(changed.applied) { _, latest in latest }
    peer.pinned = []
    peer.organisation.hidden = [b[1]]
    peer.visited(there.channels[0].id)

    // While only one group is available, neither overwrite nor acknowledge the missing order.
    var partial = there
    partial.channels.removeLast()
    let order = CloudKey(.groupOrder, scope)
    let preview = try CloudPlan(local: snapshot(tv, partial, peer, changed.result, right),
                                remote: changed.result, link: right, device: .tv)
    #expect(preview.unavailable.contains(order))
    #expect(preview.applied[order] == nil && !preview.uploads.contains(order))

    let full = snapshot(tv, there, peer, changed.result, right)
    let merged = try CloudPlan(local: full, remote: changed.result, link: right, device: .tv)
    #expect(merged.conflicts.isEmpty)
    #expect(Set(merged.uploads.map(\.kind)) == [.pin, .hidden])
    merged.applyLive(snapshot: full, scope: scope, stars: &there.favourites, live: &peer)
    right.acknowledged.merge(merged.applied) { _, latest in latest }
    #expect(there.favourites == [there.channels[1].id])
    #expect(peer.lastChannel == there.channels[0].id)
    #expect(peer.organisation.order == [b[1], b[0]] && peer.organisation.aliases.isEmpty)

    let back = snapshot(phone, here, local, merged.result, left)
    let received = try CloudPlan(local: back, remote: merged.result, link: left, device: .phone)
    received.applyLive(snapshot: back, scope: scope, stars: &here.favourites, live: &local)
    #expect(local.pinned.isEmpty && local.organisation.hidden == [a[1]])
    #expect(local.lastChannel == nil && received.uploads.isEmpty)
    let repeatDelivery = try CloudPlan(local: snapshot(tv, there, peer, merged.result, right),
                                      remote: merged.result, link: right, device: .tv)
    #expect(repeatDelivery.uploads.isEmpty && repeatDelivery.conflicts.isEmpty)
    #expect(repeatDelivery.result == merged.result)
}
