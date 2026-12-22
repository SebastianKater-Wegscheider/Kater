import CloudKit
import CryptoKit
import MediaCore

/// The development targets share one private, versioned directory. Saving
/// against the fetched change tag makes a profile removal and its contents atomic.
actor PrivateCloud: CloudStore {
    private let container: CKContainer

    init(container: CKContainer) { self.container = container }

    private func account(_ expected: String?) async throws -> String {
        try Task.checkCancellation()
        switch try await container.accountStatus() {
        case .available: break
        case .couldNotDetermine, .temporarilyUnavailable: throw CloudFailure.offline
        default: throw CloudFailure.account
        }
        let name = try await container.userRecordID().recordName
        let owner = SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
        guard expected == nil || owner == expected else { throw CloudFailure.account }
        return owner
    }

    private func read(_ expected: String?) async throws -> (CloudDirectory, CKRecord) {
        let owner = try await account(expected)
        let id = CKRecord.ID(recordName: "Kater-" + owner)
        do {
            let record = try await container.privateCloudDatabase.record(for: id)
            guard let data = record["payload"] as? Data else { throw CloudFailure.unavailable }
            let directory = try JSONDecoder().decode(CloudDirectory.self, from: data)
            guard directory.version == 1, directory.owner == owner,
                directory.profiles.allSatisfy({ $0.key == $0.value.id }) else { throw CloudFailure.unavailable }
            return (directory, record)
        } catch let error as CKError where error.code == .unknownItem {
            return (CloudDirectory(owner: owner), CKRecord(recordType: "KaterDirectory", recordID: id))
        }
    }

    func fetch(owner: String?) async throws -> CloudDirectory {
        do {
            let (directory, _) = try await read(owner)
            _ = try await account(directory.owner)
            return directory
        } catch { throw failure(error) }
    }

    func save(_ directory: CloudDirectory, replacing previous: CloudDirectory) async throws {
        do {
            let (latest, record) = try await read(previous.owner)
            guard latest == previous, directory.owner == latest.owner,
                directory.revision == latest.revision + 1 else { throw CloudFailure.changed }
            let data = try JSONEncoder().encode(directory)
            guard data.count <= 900_000 else { throw CloudFailure.tooLarge }
            record["payload"] = data
            _ = try await account(previous.owner)
            try Task.checkCancellation()
            let result = try await container.privateCloudDatabase.modifyRecords(saving: [record], deleting: [],
                savePolicy: .ifServerRecordUnchanged, atomically: false)
            guard let saved = result.saveResults[record.recordID] else { throw CloudFailure.unavailable }
            _ = try saved.get()
            _ = try await account(previous.owner)
        } catch { throw failure(error) }
    }

    private func failure(_ error: Error) -> CloudFailure {
        guard let error = error as? CKError else { return error as? CloudFailure ?? .unavailable }
        switch error.code {
        case .notAuthenticated, .permissionFailure: return .account
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited: return .offline
        case .quotaExceeded: return .storage
        case .serverRecordChanged: return .changed
        case .limitExceeded: return .tooLarge
        default: return .unavailable
        }
    }
}
