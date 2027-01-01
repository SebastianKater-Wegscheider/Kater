// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

extension DroppedNeedle {
    private struct Chart: Decodable {
        struct Item: Decodable {
            let artistName, name, title, musicbrainzId: String?
            let year: Int?
            let place: MusicCatalogue.Place?
            let inLibrary: Bool
            let requested: Bool?
        }
        let items: [Item]
    }

    /// Charts are optional. A service without charts still offers search.
    public func popularAlbums() async throws -> [MusicCatalogue.Hit] {
        try await chart(.album)
    }

    public func trendingArtists() async throws -> [MusicCatalogue.Hit] {
        try await chart(.artist)
    }

    private func chart(_ kind: MusicCatalogue.Kind) async throws -> [MusicCatalogue.Hit] {
        let data = try await read(kind == .artist ? .artists : .albums, query: ["limit": "24"])
        let chart = try Self.decode(Chart.self, data)
        let rows: [MusicCatalogue.Hit] = chart.items.prefix(24).compactMap { item in
            guard let title = kind == .artist ? item.name : item.title,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let place = item.place ?? (item.inLibrary ? .yours : .unknown)
            return MusicCatalogue.Hit(kind: kind, title: title, artist: item.artistName, disambiguation: nil,
                                      year: item.year, inLibrary: item.inLibrary, place: place,
                                      musicbrainzId: item.musicbrainzId, remoteTrack: nil,
                                      typeInfo: nil, requested: item.requested, artMissing: nil)
        }
        remember(rows)
        return rows
    }

    func remember(_ rows: [MusicCatalogue.Hit]) {
        // Periodic activity refreshes must not evict an active artist
        // just because the same items have been seen many times.
        let recent = Set(rows.prefix(128))
        seen.removeAll { recent.contains($0) }
        seen.append(contentsOf: recent)
        if seen.count > 512 { seen.removeFirst(seen.count - 512) }
    }

    public func search(_ input: String) async throws -> MusicCatalogue {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.utf8.count <= 512 else { throw Failure.invalid }
        let data = try await read(.search, query: ["q": query, "scope": "all", "limit_artists": "12",
                                                   "limit_albums": "24", "limit_tracks": "24"])
        guard let page = try? MusicCatalogue(data: data, query: query) else { throw Failure.invalid }
        remember(page.artists + page.tracks + page.albums)
        return page
    }

    public func browseSearch(_ input: String) async throws -> MusicCatalogue {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try session()
        let page = try await pages.value(for: query) { try await self.search(query) }
        _ = try session()
        remember(page.artists + page.tracks + page.albums)
        return page
    }

    /// Ignore arbitrary image URLs returned by a provider. Request a
    /// specific ID only from the same configured catalogue.
    public func artwork(for hit: MusicCatalogue.Hit) async throws -> Data {
        guard hit.artMissing != true else { throw Failure.unavailable }
        let route: CatalogueTransport.Route
        switch hit.kind {
        case .artist:
            guard let id = hit.identity else { throw Failure.unavailable }
            route = .artistImage(id)
        case .album, .track:
            let group = hit.remoteTrack.flatMap { UUID(uuidString: $0.releaseGroupMbid) }
            guard let id = hit.kind == .album ? hit.identity : group else { throw Failure.unavailable }
            route = .albumImage(id)
        }
        _ = try session()
        let data = try await pictures.value(for: route.path) { try await self.read(route, image: true) }
        _ = try session()
        return data
    }
}
#endif
