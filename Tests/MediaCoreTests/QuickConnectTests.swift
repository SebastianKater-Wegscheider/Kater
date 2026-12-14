import Foundation
import Testing

@testable import MediaCore

@Test func quickConnectAcceptsOnlyJellyfinCodes() async throws {
    #expect(Jellyfin.QuickConnect.validCode("123456"))
    for value in ["", "123", "1234567", "12345x", "①23456", "123 456", "12345\n"] {
        #expect(!Jellyfin.QuickConnect.validCode(value))
    }
    let signedOut = try Account(source: .jellyfin, address: "https://example.org")
    await #expect(throws: PlaybackIssue.rejected) {
        try await Jellyfin(signedOut).authorizeQuickConnect(code: "123456")
    }
    await #expect(throws: PlaybackIssue.invalidAddress) {
        _ = try await Jellyfin.QuickConnect(address: "https://example.org?token=unsafe")
    }
}

@Test func quickConnectUsesServerIdentityAndNewDevice() throws {
    let input = try Account(source: .jellyfin, address: "https://example.org/jellyfin")
    let client = Jellyfin(input)
    let auth = Data(#"{"User":{"Id":"123","Name":"Viewer"},"AccessToken":"new-token"}"#.utf8)
    let account = try client.authenticatedAccount(auth)
    #expect(account.id == input.id)
    #expect(account.address == input.address)
    #expect(account.username == "Viewer")
    #expect(account.userID == "123")
    for invalid in [
        #"{"User":{"Id":"123"},"AccessToken":"token"}"#,
        #"{"User":{"Id":"","Name":"Viewer"},"AccessToken":"token"}"#,
        #"{"User":{"Id":"123","Name":"Viewer"},"AccessToken":"invalid token"}"#,
        #"{"User":{"Id":"123","Name":"Viewer"},"AccessToken":""}"#,
    ] {
        #expect(throws: PlaybackIssue.rejected) { try client.authenticatedAccount(Data(invalid.utf8)) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
func quickConnectRoundTrip() async throws {
    let server = "http://127.0.0.1:18792"
    let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
    let input = try Account(source: .jellyfin, address: server, username: "Fixture", secret: password)
    let phone = Jellyfin(try await Jellyfin(input).login())
    do {
        let request = try await Jellyfin.QuickConnect(address: server)
        let cancelled = Task { try await request.waitForApproval() }
        cancelled.cancel()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(try await !request.isApproved())
        try await phone.authorizeQuickConnect(code: request.code)
        try await request.waitForApproval()
        let tv = Jellyfin(try await request.login())
        #expect(tv.account.sameJellyfinUser(as: phone.account))
        #expect(tv.account.username == phone.account.username)
        #expect(tv.account.id != phone.account.id)
        let independent = tv.account.secret != phone.account.secret
        #expect(independent)
        _ = try await tv.collections()
        try await tv.logout()
        _ = try await phone.collections()
    } catch {
        try? await phone.logout()
        throw error
    }
    try await phone.logout()
}
