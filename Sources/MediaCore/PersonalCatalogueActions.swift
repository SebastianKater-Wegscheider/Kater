// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

extension PersonalCatalogue {
    func owner() async throws -> RequestTransport.User {
        try check()
        try await vault.verifyRequestPair(pair)
        let identity = try await transport.owner()
        try check()
        guard identity.id == pair.userID else { throw Failure.expired }
        return identity
    }

    private func personalRows() async throws -> [PersonalRequest] {
        var rows: [PersonalRequest] = []
        var ids = Set<String>()
        var cursor: String?
        var visited = Set<String>()
        var offset = 0
        for _ in 0..<40 {
            try check()
            let page: [PersonalRequest]
            let more: Bool
            switch pair.service {
            case .books:
                var query = ["myOnly": "true", "type": "audiobook", "take": "50"]
                if let cursor { query["cursor"] = cursor }
                let response: BookHistory = try await transport.get("requests", query)
                page = response.requests.compactMap { $0.row(owner: pair.userID) }
                cursor = response.nextCursor
                if let cursor {
                    guard !cursor.isEmpty, visited.insert(cursor).inserted else { throw Failure.invalid }
                }
                more = cursor != nil
            case .seerr:
                let response: VideoHistory = try await transport.get("user/\(pair.userID)/requests",
                                                                      ["take": "50", "skip": String(offset)])
                page = response.results.compactMap { $0.row(owner: pair.userID) }
                offset += response.results.count
                more = offset < response.pageInfo.results
                guard !more || !response.results.isEmpty else { throw Failure.invalid }
            }
            rows.append(contentsOf: page.filter { ids.insert($0.id).inserted })
            if !more { return rows }
        }
        // Never allow a partial history to authorize another submission.
        throw Failure.unavailable
    }

    private func update() async throws -> (RequestTransport.User, [PersonalRequest]) {
        let version = UUID()
        generation = version
        let identity = try await owner()
        let rows = try await personalRows()
        try check()
        guard generation == version else { throw Failure.changed }
        let activity = try await vault.personalActivity(pair, rows: rows)
        try check()
        guard generation == version else { throw Failure.changed }
        return (identity, activity)
    }

    public func history() async throws -> [PersonalRequest] {
        guard !submitting else { throw Failure.changed }
        return try await update().1
    }

    public func refreshed(_ record: PersonalRequest) async throws -> PersonalRequest {
        guard pair.service == record.item.service, record.state != .uncertain else { return record }
        _ = try await owner()
        if pair.service == .books {
            guard !record.id.isEmpty, record.id.utf8.count <= 128,
                  record.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                      (97...122).contains($0) || $0 == 45 || $0 == 95 }) else { throw Failure.invalid }
            let response: BookReply = try await transport.get("requests/" + record.id)
            try check()
            guard let row = response.request.row(owner: pair.userID), row.id == record.id else { throw Failure.changed }
            return row.preserving(record.item)
        }
        let exact = try await detail(record.item)
        return PersonalRequest(id: record.id, item: exact, seasons: record.seasons, state: record.state, libraryAsin: nil)
    }

    private func validated(_ item: RequestTitle, seasons: Set<Int>) async throws -> (RequestTitle, Int?) {
        guard item.reliable, item.service == pair.service, !item.held,
              (item.kind == .tv) == !seasons.isEmpty else { throw Failure.invalid }
        let (identity, rows) = try await update()
        guard identity.permits(item.kind) else { throw Failure.forbidden }
        guard !rows.contains(where: { $0.overlaps(item, seasons: seasons) }) else { throw Failure.duplicate }
        if item.kind == .audiobook { return (item, nil) }
        let current = try await detail(item)
        guard !current.held else { throw Failure.duplicate }
        let allowed = Set(current.seasons.filter { !$0.held && $0.count > 0 }.map(\.id))
        guard seasons.isSubset(of: allowed) else { throw Failure.changed }
        let quota: Quotas = try await transport.get("user/\(pair.userID)/quota")
        let limit = item.kind == .movie ? quota.movie : quota.tv
        guard !limit.restricted, limit.remaining.map({ $0 >= max(1, seasons.count) }) ?? true else { throw Failure.quota }
        return (current, limit.remaining)
    }

    public func review(_ item: RequestTitle, seasons: Set<Int> = []) async throws -> RequestReview {
        guard !submitting else { throw Failure.changed }
        confirmation = nil
        let (current, remaining) = try await validated(item, seasons: seasons)
        try check()
        guard !submitting else { throw Failure.changed }
        let result = RequestReview(id: UUID(), account: pair.id, item: current, seasons: seasons, remaining: remaining)
        confirmation = result
        return result
    }

    public func cancel(_ review: RequestReview) {
        if review.id == confirmation?.id { confirmation = nil }
    }

    public func submit(_ review: RequestReview) async throws -> PersonalRequest {
        try check()
        guard confirmation?.id == review.id, review.account == pair.id, !submitting else { throw Failure.changed }
        confirmation = nil
        submitting = true
        defer { submitting = false }
        let (item, _) = try await validated(review.item, seasons: review.seasons)
        guard item == review.item else { throw Failure.changed }
        let provisional = PersonalRequest(id: review.id.uuidString, item: item, seasons: review.seasons,
                                          state: .uncertain, libraryAsin: nil)
        try check()
        try await vault.reserveRequest(provisional, from: pair)
        let answer: PersonalRequest
        do {
            try check()
            let row: PersonalRequest?
            if item.kind == .audiobook {
                guard let author = item.author else { throw Failure.invalid }
                let book = BookSubmission.Edition(asin: item.externalID, title: item.title,
                                                  author: author, narrator: item.narrator)
                let reply: BookReply = try await transport.post("requests", BookSubmission(audiobook: book))
                row = reply.request.row(owner: pair.userID)
            } else {
                guard let id = Int(item.externalID) else { throw Failure.invalid }
                let data = VideoSubmission(mediaType: item.kind.rawValue, mediaId: id,
                                           seasons: item.kind == .tv ? review.seasons.sorted() : nil)
                let reply: VideoActivity = try await transport.post("request", data)
                row = reply.row(owner: pair.userID)
            }
            guard let row, row.item.id == item.id, row.seasons == review.seasons else { throw Failure.uncertain }
            answer = PersonalRequest(id: row.id, item: item, seasons: row.seasons, state: row.state, libraryAsin: row.libraryAsin)
        } catch let failure as Failure where [.expired, .forbidden, .quota].contains(failure) {
            try await vault.reconcileRequests(pair, replacing: [provisional.id], with: nil)
            throw failure
        } catch {
            // Duplicate responses and ambiguous failures require a new personal
            // status read. Do not retry the POST, even across a forced quit.
            throw Failure.uncertain
        }
        try await vault.reconcileRequests(pair, replacing: [provisional.id], with: answer)
        try check()
        return answer
    }
}
#endif
