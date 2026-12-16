import Foundation
@testable import MediaCore
import Testing

private actor ConnectFixture {
    let device: UUID
    var confirmed = false
    var identity = "C1"
    var exchanges = 0

    init(_ device: UUID) { self.device = device }

    func confirm() { confirmed = true }
    func replaceServer() { identity = "unrelated" }

    func send(_ request: URLRequest) throws -> Data {
        let url = try #require(request.url)
        let token = request.value(forHTTPHeaderField: "X-Emby-Token")
        let global = request.value(forHTTPHeaderField: "X-Connect-UserToken")
        #expect(!url.absoluteString.contains("access-"))
        if url.host() == "connect.emby.media" {
            #expect(token == nil)
            #expect(request.value(forHTTPHeaderField: "X-Application") == "Kater/0.1.0")
        } else {
            #expect(url.host() == "approved.example")
            #expect(global == nil)
        }
        let response: Any
        switch url.path {
        case "/service/pin":
            let sent = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? url.query ?? ""
            #expect(sent.contains(device.uuidString))
            response = ["DeviceId": device.uuidString, "Pin": "abc123", "IsConfirmed": confirmed] as [String: Any]
        case "/service/pin/authenticate":
            #expect(confirmed && request.httpMethod == "POST")
            response = ["AccessToken": "access-cloud", "UserId": "clouduser"]
        case "/service/servers":
            #expect(global == "access-cloud")
            response = [
                ["SystemId": "C1", "AccessKey": "access-first", "Url": "https://approved.example/base",
                 "LocalAddress": "http://insecure.example", "Name": "First"],
                ["SystemId": "C2", "AccessKey": "access-second", "Url": "https://second.example/emby",
                 "LocalAddress": "https://second.example/emby"],
                ["SystemId": "C3", "AccessKey": "access-third", "Url": "https://x:secret@bad.example/"],
                ["SystemId": "C4", "AccessKey": "access-fourth", "Url": "https://bad.example?leak=1"]
            ]
        case "/base/emby/System/Info/Public":
            #expect(token == nil && request.value(forHTTPHeaderField: "Authorization") == nil)
            response = ["Id": identity]
        case "/base/emby/Connect/Exchange":
            exchanges += 1
            #expect(token == "access-first")
            #expect(url.query?.contains("ConnectUserId=clouduser") == true)
            #expect(request.value(forHTTPHeaderField: "X-Emby-Authorization")?.hasPrefix("Emby ") == true)
            response = ["LocalUserId": "viewer", "AccessToken": "access-local-\(exchanges)"]
        case "/base/emby/Users/viewer":
            #expect(token == "access-local-\(exchanges)")
            response = ["Id": "viewer", "Name": "Fixture"]
        default: throw PlaybackIssue.invalidAddress
        }
        return try JSONSerialization.data(withJSONObject: response)
    }
}

@Test func embyPairingIsScopedAndRechecksServerIdentity() async throws {
    let device = UUID()
    let provider = ConnectFixture(device)
    let flow = EmbyConnect(device: device) { try await provider.send($0) }
    let code = try await flow.requestCode()
    #expect(try await flow.servers(after: code) == nil)
    await provider.confirm()
    let choices = try #require(try await flow.servers(after: code))
    #expect(choices.compactMap { $0.url.host() } == ["approved.example", "second.example"])
    let profile = UUID()
    let login = try await flow.login(choices[0], profile: profile)
    #expect(login.usesEmbyConnect && login.profileID == profile && login.secret == "access-local-1")
    let data = try JSONEncoder().encode(login)
    #expect(data.range(of: Data("access-cloud".utf8)) == nil)
    #expect(data.range(of: Data("access-second".utf8)) == nil)
    let renewed = try await flow.renew(JSONDecoder().decode(Account.self, from: data))
    #expect(renewed.id == login.id && login.canRenew(with: renewed) && renewed.secret == "access-local-2")
    await #expect(throws: PlaybackIssue.rejected) {
        try await flow.login(choices[1], profile: profile, previous: login)
    }
    await provider.replaceServer()
    await #expect(throws: PlaybackIssue.rejected) { try await flow.renew(renewed) }
    #expect(await provider.exchanges == 2)
}

@Test func embyManualAddressAndUserRoutes() throws {
    let emby = try Account(source: .emby, address: "https://media.example/base/emby/", secret: "token", userID: "u")
    let jellyfin = try Account(source: .jellyfin, address: emby.address.absoluteString, secret: "token", userID: "u")
    #expect(!emby.canRenew(with: jellyfin))
    #expect(emby.address.path == "/base/emby")
    #expect(try Emby.resource("UserPlayedItems/22", userID: "u") == "Users/u/PlayedItems/22")
    #expect(throws: PlaybackIssue.invalidData) { try Emby.resource("UserPlayedItems/../22", userID: "u") }
    #expect(throws: PlaybackIssue.rejected) { try Emby.resource("Items", userID: "bad/id") }
}
