import Darwin
import Foundation

@main
struct CatalogueBenchmark {
    static func main() async throws {
        let count = Int(CommandLine.arguments[1])!
        let films = (0..<count).map { number -> Film in
            let source = number.isMultiple(of: 2) ? "A" : "B"
            let id = String(number)
            return Film(id: source + "/" + id, itemID: id, title: number == count - 1 ? "Distant lighthouse" : "Film " + id,
                series: nil, seriesID: nil, episode: nil, overview: "", position: 0, duration: 5400, imageID: nil, year: 2005)
        }
        let start = DispatchTime.now().uptimeNanoseconds
        func elapsed() -> Double { Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 }
        let catalogue = Catalogue(films)
        #if UNIFIED
            let index = LibraryDiscovery(catalogue: catalogue, films: films, scoped: true)
            let groups = TitleMatches(catalogue: catalogue)
        #else
            let index = LibraryDiscovery(catalogue: catalogue, films: films)
        #endif
        let loaded = elapsed()
        let found = try await index.search("lighthouse", scope: .all)
        #if UNIFIED
            let items = groups.unique(found.titles)
        #else
            let items = found.titles
        #endif
        precondition(items.count == 1 && items.first?.suggested.id == films.last?.id)
        let actionable = elapsed()
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        let row = ["index_ms": loaded, "actionable_ms": actionable,
            "search_ms": actionable - loaded, "peak_mib": Double(usage.ru_maxrss) / 1048576]
        print(String(decoding: try JSONEncoder().encode(row), as: UTF8.self))
        withExtendedLifetime((index, catalogue)) {}
    }
}
