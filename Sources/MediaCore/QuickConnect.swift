import Foundation

extension Jellyfin {
    public enum QuickConnectError: Error, LocalizedError, Sendable {
        case unavailable, expired, invalidCode

        public var errorDescription: String? {
            switch self {
            case .unavailable: "Quick Connect is unavailable on this server. Sign in with a password instead."
            case .expired: "This code has expired. Request a new code."
            case .invalidCode: "Check the six digits and make sure both devices use the same Jellyfin server."
            }
        }
    }

    /// The requesting installation owns the secret and its new device ID.
    /// Only the short code crosses to the device approving the sign-in.
    public struct QuickConnect: Sendable {
        public let code: String
        private let secret: String
        private let client: Jellyfin
        private let deadline: ContinuousClock.Instant

        public init(address: String, profileID: UUID? = nil) async throws {
            let client = Jellyfin(try Account(source: .jellyfin, address: address, profileID: profileID))
            let data: Data
            do {
                data = try await client.request("QuickConnect/Initiate", post: Data("{}".utf8))
            } catch PlaybackIssue.rejected, PlaybackIssue.missing {
                throw QuickConnectError.unavailable
            }
            struct Request: Decodable {
                let Code: String
                let Secret: String
            }
            guard let request = try? JSONDecoder().decode(Request.self, from: data),
                Self.validCode(request.Code), !request.Secret.isEmpty
            else { throw PlaybackIssue.invalidData }
            self.client = client
            code = request.Code
            secret = request.Secret
            deadline = .now + .seconds(600)
        }

        public static func validCode(_ code: String) -> Bool {
            code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) }
        }

        func isApproved() async throws -> Bool {
            struct Status: Decodable { let Authenticated: Bool }
            do {
                let data = try await client.request("QuickConnect/Connect", ["secret": secret])
                guard let status = try? JSONDecoder().decode(Status.self, from: data)
                else { throw PlaybackIssue.invalidData }
                return status.Authenticated
            } catch PlaybackIssue.missing {
                throw QuickConnectError.expired
            } catch PlaybackIssue.rejected {
                throw QuickConnectError.unavailable
            }
        }

        public func waitForApproval() async throws {
            while true {
                try await Task.sleep(for: .seconds(3))
                guard .now < deadline else { throw QuickConnectError.expired }
                if try await isApproved() { return }
            }
        }

        public func login() async throws -> Account {
            try Task.checkCancellation()
            guard .now < deadline else { throw QuickConnectError.expired }
            let body = try JSONEncoder().encode(["Secret": secret])
            do {
                let data = try await client.request("Users/AuthenticateWithQuickConnect", post: body)
                return try client.authenticatedAccount(data)
            } catch PlaybackIssue.missing, PlaybackIssue.rejected {
                throw QuickConnectError.expired
            }
        }
    }

    /// Call only after the signed-in user explicitly approves the other device.
    public func authorizeQuickConnect(code: String) async throws {
        guard account.source == .jellyfin, !account.userID.isEmpty, !account.secret.isEmpty
        else { throw PlaybackIssue.rejected }
        guard QuickConnect.validCode(code) else { throw QuickConnectError.invalidCode }
        do {
            let data = try await request("QuickConnect/Authorize", ["code": code], post: Data("{}".utf8))
            guard let approved = try? JSONDecoder().decode(Bool.self, from: data) else { throw PlaybackIssue.invalidData }
            guard approved else { throw QuickConnectError.invalidCode }
        } catch PlaybackIssue.missing {
            throw QuickConnectError.invalidCode
        }
    }
}
