// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

// Decode only fields used to identify a recording, a season or the current
// user's activity. No cover URLs, acquisition history or other account data.
extension PersonalCatalogue {
    struct VideoResults: Decodable { let results: [Video] }
    struct Video: Decodable {
        struct Season: Decodable { let seasonNumber: Int; let episodeCount: Int? }
        struct Info: Decodable {
            struct Part: Decodable { let seasonNumber, status: Int }
            struct Existing: Decodable {
                struct Part: Decodable { let seasonNumber: Int }
                let status: Int
                let seasons: [Part]?
            }
            let status: Int?
            let seasons: [Part]?
            let requests: [Existing]?
        }
        let id: Int
        let mediaType, title, name, releaseDate, firstAirDate: String?
        let seasons: [Season]?
        let mediaInfo: Info?

        func item(_ expected: RequestTitle.Kind? = nil) -> RequestTitle? {
            guard id > 0, let kind = expected ?? mediaType.flatMap(RequestTitle.Kind.init(rawValue:)),
                  kind == .movie || kind == .tv, mediaType == nil || mediaType == kind.rawValue,
                  let label = kind == .movie ? title : name else { return nil }
            let info = mediaInfo
            let active = info?.requests?.filter { [1, 2, 5].contains($0.status) } ?? []
            let ordered = Set(active.flatMap { $0.seasons ?? [] }.map(\.seasonNumber))
            let held = Set((info?.seasons ?? []).filter { [2, 3, 4, 5, 6].contains($0.status) }.map(\.seasonNumber))
            var seen = Set<Int>()
            let parts = (seasons ?? []).compactMap { part -> RequestTitle.Season? in
                let n = part.seasonNumber
                guard (0...100000).contains(n), seen.insert(n).inserted else { return nil }
                return .init(id: n, count: max(0, part.episodeCount ?? 0), held: held.contains(n) || ordered.contains(n))
            }
            let date = kind == .movie ? releaseDate : firstAirDate
            let blocked = info?.status == 6 || (kind == .movie && (!active.isEmpty || [2, 3, 4, 5].contains(info?.status ?? 0)))
            let item = RequestTitle(kind: kind, externalID: String(id), title: label, year: date.map { String($0.prefix(4)) },
                                    seasons: parts, held: blocked)
            return item.reliable ? item : nil
        }
    }

    struct BookResults: Decodable { let results: [Book] }
    struct Book: Decodable {
        let asin, audibleAsin, libraryAsin, title, author, narrator, language, formatType, releaseDate: String?
        let durationMinutes: Int?
        let isAvailable, isRequested, abridged: Bool?

        var item: RequestTitle? {
            guard let code = audibleAsin ?? asin, let title, let author else { return nil }
            let format = formatType?.lowercased()
            let abridgement = abridged ?? (format == "abridged" ? true : format == "unabridged" ? false : nil)
            let result = RequestTitle(kind: .audiobook, externalID: code, title: title,
                                      year: releaseDate.map { String($0.prefix(4)) }, author: author,
                                      narrator: narrator, language: language, abridged: abridgement,
                                      minutes: durationMinutes, held: isAvailable == true || isRequested == true)
            return result.reliable ? result : nil
        }
    }

    struct VideoActivity: Decodable {
        struct User: Decodable { let id: Int }
        struct Media: Decodable { let mediaType: String; let tmdbId: Int }
        struct Part: Decodable { let seasonNumber: Int }
        let id, status: Int
        let requestedBy: User?
        let media: Media
        let seasons: [Part]?

        func row(owner: String) -> PersonalRequest? {
            guard id > 0, let user = requestedBy, String(user.id) == owner,
                  let kind = RequestTitle.Kind(rawValue: media.mediaType), kind != .audiobook, media.tmdbId > 0 else { return nil }
            let state: PersonalRequest.State = switch status {
            case 1: .pending
            case 2: .approved
            case 3: .denied
            case 4: .failed
            case 5: .complete
            default: .unknown
            }
            let item = RequestTitle(kind: kind, externalID: String(media.tmdbId), title: "TMDB · \(media.tmdbId)")
            return .init(id: String(id), item: item, seasons: Set(seasons?.map(\.seasonNumber) ?? []), state: state, libraryAsin: nil)
        }
    }

    struct BookActivity: Decodable {
        let id, userId, type, status: String
        let audiobook: Book?
        func row(owner: String) -> PersonalRequest? {
            guard userId == owner, type == "audiobook", !id.isEmpty,
                  let book = audiobook?.item else { return nil }
            let state: PersonalRequest.State = switch status {
            case "pending", "awaiting_approval": .pending
            case "awaiting_release": .upcoming
            case "approved": .approved
            case "processing", "downloading", "awaiting_search", "awaiting_import", "searching": .processing
            case "available", "downloaded": .complete
            case "denied", "rejected": .denied
            case "cancelled", "canceled": .cancelled
            case "failed": .failed
            default: .unknown
            }
            return .init(id: id, item: book, seasons: [], state: state,
                         libraryAsin: audiobook?.libraryAsin.flatMap { RequestTitle.asin($0) ? $0 : nil })
        }
    }

    struct BookHistory: Decodable { let requests: [BookActivity]; let nextCursor: String? }
    struct VideoHistory: Decodable {
        struct Page: Decodable { let results: Int }
        let results: [VideoActivity]
        let pageInfo: Page
    }
    struct Quotas: Decodable {
        struct Limit: Decodable { let restricted: Bool; let remaining: Int? }
        let movie, tv: Limit
    }
    struct BookSubmission: Encodable {
        struct Edition: Encodable {
            let asin, title, author: String
            let narrator: String?
        }
        let audiobook: Edition
    }
    struct VideoSubmission: Encodable {
        let mediaType: String
        let mediaId: Int
        let seasons: [Int]?
    }
    struct BookReply: Decodable { let request: BookActivity }
}
#endif
