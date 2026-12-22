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
