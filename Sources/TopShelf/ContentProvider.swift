import Foundation
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping ((any TVTopShelfContent)?) -> Void) {
        completionHandler(content())
    }

    private func content() -> (any TVTopShelfContent)? {
        guard let directory = HomeShelf.directory, let shelf = HomeShelf.read(from: directory) else { return nil }
        let sections = shelf.sections.compactMap { section -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? in
            let items = section.items.compactMap { entry -> TVTopShelfSectionedItem? in
                let url = directory.appendingPathComponent(entry.imageName)
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                let item = TVTopShelfSectionedItem(identifier: entry.token.uuidString)
                item.title = entry.title
                item.imageShape = .hdtv
                item.setImageURL(url, for: .screenScale1x)
                item.setImageURL(url, for: .screenScale2x)
                item.playbackProgress = entry.progress
                item.playAction = TVTopShelfAction(url: HomeShelf.Link(token: entry.token, play: true).url)
                item.displayAction = entry.progress > 0 ? item.playAction :
                    TVTopShelfAction(url: HomeShelf.Link(token: entry.token, play: false).url)
                return item
            }
            guard !items.isEmpty else { return nil }
            let collection = TVTopShelfItemCollection(items: items)
            collection.title = section.title
            return collection
        }
        return sections.isEmpty ? nil : TVTopShelfSectionedContent(sections: sections)
    }
}
