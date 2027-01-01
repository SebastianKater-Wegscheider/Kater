import Foundation

extension Jellyfin {
    /// Match the playable set used by library(). Count changes also detect
    /// deletions and backfills that don't appear at the head of the result.
    public func hasNewItems(comparedTo shelf: Shelf) async throws -> Bool {
        guard account.source == .jellyfin else { throw PlaybackIssue.unsupported }
        let data = try await request("Items", [
            "userId": account.userID, "recursive": "true", "includeItemTypes": "Movie,Episode",
            "sortBy": "DateCreated", "sortOrder": "Descending", "fields": "DateCreated",
            "enableImages": "false", "enableUserData": "false", "enableTotalRecordCount": "true",
            "limit": "24",
        ])
        // An older server may omit fields this optimisation needs. Let the
        // regular paged read establish the result in that case.
        return (try? Self.needsReload(data, comparedTo: shelf)) ?? true
    }

    static func needsReload(_ data: Data, comparedTo shelf: Shelf) throws -> Bool {
        struct Page: Decodable {
            struct Row: Decodable { let Id: String; let DateCreated: String? }
            let Items: [Row]
            let TotalRecordCount: Int?
        }
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard page.TotalRecordCount == shelf.films.count,
            page.Items.count == min(24, shelf.films.count),
            Set(page.Items.map(\.Id)).count == page.Items.count else { return true }
        var records = Dictionary(uniqueKeysWithValues: page.Items.map { ($0.Id, $0) })
        for film in shelf.films {
            if let row = records.removeValue(forKey: film.itemID), row.DateCreated != film.added { return true }
        }
        return !records.isEmpty
    }

    func eventRequest() throws -> URLRequest {
        guard account.source == .jellyfin, !account.secret.isEmpty, !account.userID.isEmpty,
            var parts = URLComponents(url: account.address.appending(path: "socket"), resolvingAgainstBaseURL: false)
        else { throw PlaybackIssue.unsupported }
        parts.scheme = parts.scheme?.lowercased() == "https" ? "wss" : "ws"
        guard let url = parts.url else { throw PlaybackIssue.invalidAddress }
        var request = URLRequest(url: url)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        return request
    }

    enum LibraryEvent: Equatable {
        case changed, keepAlive(Int)

        static func parse(_ data: Data) -> Self? {
            struct Envelope: Decodable {
                let MessageType: String
                let Data: Int?
                enum CodingKeys: CodingKey { case MessageType, Data }
                init(from decoder: Decoder) throws {
                    let values = try decoder.container(keyedBy: CodingKeys.self)
                    MessageType = try values.decode(String.self, forKey: .MessageType)
                    Data = try? values.decode(Int.self, forKey: .Data)
                }
            }
            guard let message = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
            switch message.MessageType {
            case "LibraryChanged": return .changed
            case "ForceKeepAlive": return .keepAlive(max(1, min(30, (message.Data ?? 60) / 2)))
            default: return nil
            }
        }
    }

    /// Events are hints. Only an authenticated catalogue read can change a shelf.
    func listen(_ notify: @MainActor @Sendable @escaping (JellyfinUpdates.Trigger) -> Void) async {
        guard let request = try? eventRequest() else { return }
        var delay = 2
        var reconnecting = false
        while !Task.isCancelled {
            let socket = HTTP.libraryEvents.webSocketTask(with: request)
            socket.maximumMessageSize = 1024 * 1024
            do {
                try await withTaskCancellationHandler {
                    var pulse: Task<Void, Never>?
                    defer { pulse?.cancel() }
                    socket.resume()
                    var first = true
                    while !Task.isCancelled {
                        let message = try await socket.receive()
                        try Task.checkCancellation()
                        if first {
                            if reconnecting { await notify(.poll) }
                            first = false
                            delay = 2
                        }
                        let bytes: Data
                        switch message {
                        case .data(let data): bytes = data
                        case .string(let text): bytes = Data(text.utf8)
                        @unknown default: continue
                        }
                        switch LibraryEvent.parse(bytes) {
                        case .changed: await notify(.change)
                        case .keepAlive(let seconds):
                            pulse?.cancel()
                            pulse = Task {
                                while !Task.isCancelled {
                                    do {
                                        try await socket.send(.string(#"{"MessageType":"KeepAlive"}"#))
                                        try await Task.sleep(for: .seconds(seconds))
                                    } catch {
                                        if !Task.isCancelled { socket.cancel() }
                                        return
                                    }
                                }
                            }
                        case nil: break
                        }
                    }
                } onCancel: { socket.cancel() }
            } catch {
                // A server or proxy without WebSockets can still answer normal reads.
            }
            socket.cancel()
            guard !Task.isCancelled else { return }
            if let status = (socket.response as? HTTPURLResponse)?.statusCode {
                if [401, 403, 404, 405].contains(status) { return }
                if status == 429 { delay = 300 }
            }
            reconnecting = true
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            delay = min(delay * 2, 300)
        }
    }
}

extension Shelf {
    /// Do not rewind a playing title or an unsent local edit when the
    /// server pushes a catalogue update. Keep the provider's other rows.
    public mutating func keepJellyfinProgress(from old: Shelf, protecting ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let previous = Dictionary(old.films.lazy.filter { ids.contains($0.itemID) }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        var retained = Set<String>()
        for i in films.indices {
            guard let local = previous[films[i].id] else { continue }
            films[i].position = local.position
            films[i].played = local.played
            films[i].lastPlayed = local.lastPlayed
            retained.insert(local.id)
        }
        resumeIDs = old.resumeIDs.filter(retained.contains) + resumeIDs.filter { !retained.contains($0) }
    }
}

/// One observer per active connection. Merge bursts while preserving a stronger
/// request that arrives during a probe or a full, paginated refresh.
@MainActor
public final class JellyfinUpdates {
    public enum Trigger: Int, Sendable { case poll, activation, change }
    private var listener: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var pending: Trigger?
    private var running: Trigger?
    private let perform: @MainActor (Trigger) async -> Void
    private let coalescing: Duration

    public init(
        account: Account, interval: Duration = .seconds(15 * 60), coalescing: Duration = .seconds(1),
        perform: @escaping @MainActor (Trigger) async -> Void
    ) {
        self.perform = perform
        self.coalescing = coalescing
        guard account.source == .jellyfin else { return }
        listener = Task { [weak self] in
            await Jellyfin(account).listen { [weak self] trigger in self?.request(trigger) }
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { return }
                self?.request(.poll)
            }
        }
    }

    public func request(_ trigger: Trigger) {
        guard timer != nil else { return }
        // Redundant scene activations can arrive while a cold-start check
        // is in flight. A real catalogue change always deserves a new read.
        if trigger != .change, running == trigger { return }
        if trigger.rawValue > (pending?.rawValue ?? -1) { pending = trigger }
        guard worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            defer { worker = nil }
            while let next = pending, !Task.isCancelled {
                if next == .change {
                    do { try await Task.sleep(for: coalescing) } catch { return }
                }
                pending = nil
                running = next
                await perform(next)
                running = nil
            }
        }
    }

    public func stop() {
        listener?.cancel()
        timer?.cancel()
        timer = nil
        worker?.cancel()
        pending = nil
    }

    deinit {
        listener?.cancel()
        timer?.cancel()
        worker?.cancel()
    }
}
