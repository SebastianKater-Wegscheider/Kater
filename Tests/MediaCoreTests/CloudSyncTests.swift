import Foundation
import Testing
@testable import MediaCore

struct CloudSyncTests {
    @Test func profileIsolationAndDeletion() throws {
        var directory = CloudDirectory(owner: "A")
        let one = CloudProfile(name: "Robin")
        let two = CloudProfile(name: "Robin")
        try directory.replace(one, creating: true)
        try directory.replace(two, creating: true)
        let phone = UUID()
        var link = CloudLink(owner: "A", local: phone, remote: one.id, categories: CloudCategory.initial)
        try link.check(directory, localID: phone)
        #expect(throws: CloudFailure.account) { try link.check(directory, localID: UUID()) }
        #expect(throws: CloudFailure.account) { try link.check(CloudDirectory(owner: "B"), localID: phone) }
        let old = directory
        directory.remove(one.id)
        #expect(directory.profiles == [two.id: two])
        #expect(throws: CloudFailure.removed) { try directory.replace(one) }
        #expect(throws: CloudFailure.removed) { try link.check(directory, localID: phone) }
        link.revision = directory.revision
        #expect(throws: CloudFailure.changed) { try link.check(old, localID: phone) }
    }

    @Test func offlinePeerAndDuplicateDelivery() throws {
        let profile = CloudProfile(name: "Robin")
        var phone = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        var tv = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        let key = CloudKey(.connection, "fiction")
        var state = CloudSnapshot()
        state.set(key, .source(.plex))
        let first = try CloudPlan(local: state, remote: profile, link: phone, device: .phone)
        phone.acknowledged = first.applied
        tv.acknowledged = first.applied
        let absent = try CloudPlan(local: .init(), remote: first.result, link: tv, device: .tv)
        #expect(absent.unavailable == [key] && absent.result == first.result)
        var deleted = state
        deleted.set(key, nil)
        let next = try CloudPlan(local: deleted, remote: first.result, link: phone, device: .phone)
        let retry = try CloudPlan(local: state, remote: next.result, link: tv, device: .tv)
        #expect(retry.applied[key]?.value == nil && retry.uploads.isEmpty)
        tv.acknowledged = retry.applied
        let repeated = try CloudPlan(local: deleted, remote: next.result, link: tv, device: .tv)
        #expect(repeated.result == next.result && repeated.uploads.isEmpty)
        tv.suspended = true
        #expect(throws: CloudFailure.locked) {
            try CloudPlan(local: state, remote: next.result, link: tv, device: .tv)
        }
    }
}

extension CloudSyncTests {
    @Test func sourceIdentityAndSafeEncoding() throws {
        func server(_ user: String) throws -> Account {
            try Account(source: .jellyfin, address: "https://nord.example", username: "viewer",
                secret: "session-secret", userID: user, name: "Nord")
        }
        let profile = CloudProfile(name: "Robin")
        var link = CloudLink(owner: "A", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
        let one = try server("user-a"), second = try server("user-b"), other = try server("user-a")
        let scope = try profile.sourceReference(one)
        #expect(try profile.sourceReference(other) == scope)
        #expect(try profile.sourceReference(second) != scope)
        #expect(try CloudProfile(name: "Robin").sourceReference(one) != scope)
        var snapshot = CloudSnapshot()
        snapshot.sources([one, second, other], profile: profile, link: link)
        #expect(snapshot.matches.count == 1 && snapshot.ambiguous[scope]?.count == 2)
        link.bindings[scope] = other.id
        var paired = CloudSnapshot()
        paired.sources([one, second, other], profile: profile, link: link)
        #expect(paired.matches[scope] == other.id)
        let plan = try CloudPlan(local: paired, remote: profile, link: link, device: .phone)
        let payload = String(decoding: try JSONEncoder().encode(plan.result), as: UTF8.self)
        for word in ["nord.example", "viewer", "session-secret", "user-a", "user-b", one.id.uuidString] {
            #expect(!payload.contains(word))
        }
    }
}
