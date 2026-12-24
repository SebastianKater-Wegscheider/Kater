#if os(tvOS)
    import CryptoKit
    import MediaCore
    import SwiftUI
    import TVServices
    import UIKit

    enum TVShelfStatus {
        case preparing, empty, unavailable, ready
    }

    extension EnvironmentValues {
        @Entry var tvShelfStatus: TVShelfStatus = .preparing
    }

    /// The extension sees only small local pictures, display labels and random
    /// actions. Resolve those actions again against the current profile in Kater.
    @MainActor
    struct TVTopShelf: ViewModifier {
        @Environment(Library.self) private var library
        @Environment(\.locale) private var locale
        @Environment(\.scenePhase) private var phase
        @AppStorage("browse.topShelf") private var enabled = false
        @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
        @State private var status: TVShelfStatus = .preparing
        private static let aliases = "browse.shelfActions"

        private struct Plan: Equatable {
            let watching: [Film]
            let suggestions: [Film]
            let profile: UUID
            let language: String
            let hideSpoilers: Bool
            let background: Bool
        }

        static func allowed(_ library: Library) -> Bool {
            HomeShelf.eligible(enabled: UserDefaults.standard.bool(forKey: "browse.topShelf"),
                profiles: library.profiles.count, protected: library.profile.protected,
                locked: library.selectingProfile || library.switching)
        }

        private static func key(_ film: Film, profile: UUID) -> String {
            Data(SHA256.hash(data: Data((profile.uuidString + "/" + film.id).utf8))).base64EncodedString()
        }

        private static func available(_ film: Film, in library: Library) -> Bool {
            guard let account = library.account(for: film), !library.isTemporary(account.id),
                library.failures[account.id] != .rejected, !library.isDismissed(film) else { return false }
            return library.visibleServers.contains { $0.id == account.id }
        }

        static func resolve(_ link: HomeShelf.Link, in library: Library) -> Film? {
            guard library.restored, allowed(library), let directory = HomeShelf.directory,
                let snapshot = HomeShelf.read(from: directory),
                snapshot.sections.contains(where: { $0.items.contains { $0.token == link.token } }),
                let digest = UserDefaults.standard.dictionary(forKey: aliases)?[link.token.uuidString] as? String
            else { return nil }
            return library.films.first {
                key($0, profile: library.profile.id) == digest && available($0, in: library)
            }
        }

        private var plan: Plan? {
            guard enabled, !library.selectingProfile, !library.switching else { return nil }
            // Do not discard the action that launched a cold app while restoring its catalogue.
            guard library.restored, Self.allowed(library) else { return nil }
            var seen = Set<String>()
            func include(_ film: Film) -> Bool {
                Self.available(film, in: library) && seen.insert(library.matches.group(for: film)).inserted
            }
            var watching = [Film]()
            for film in library.continueWatching + library.nextUp where include(film) {
                watching.append(film)
                if watching.count == 6 { break }
            }
            let suggestions = library.catalogue.shelfSuggestions(
                recommendations: library.discovery.recommendations, include: include)
            return Plan(watching: watching, suggestions: suggestions, profile: library.profile.id,
                language: locale.identifier, hideSpoilers: hideSpoilers, background: phase == .background)
        }

        private enum State: Equatable {
            case restoring, clear, show(Plan)
        }

        func body(content: Content) -> some View {
            let current = plan
            let restoring = enabled && !library.restored && !library.selectingProfile && !library.switching
            let state: State = restoring ? .restoring : current.map(State.show) ?? .clear
            return content.environment(\.tvShelfStatus, status).task(id: state) {
                guard !restoring else { return }
                guard let directory = HomeShelf.directory else {
                    status = .unavailable
                    return
                }
                guard let current, !(current.watching.isEmpty && current.suggestions.isEmpty) else {
                    status = .empty
                    Self.clear(directory)
                    return
                }
                await publish(current, to: directory)
            }
        }

        private static func clear(_ directory: URL) {
            UserDefaults.standard.removeObject(forKey: aliases)
            guard FileManager.default.fileExists(atPath: directory.path) else { return }
            try? FileManager.default.removeItem(at: directory)
            TVTopShelfContentProvider.topShelfContentDidChange()
        }

        private func publish(_ plan: Plan, to directory: URL) async {
            let manager = FileManager.default
            let defaults = UserDefaults.standard
            let previous = defaults.dictionary(forKey: Self.aliases) as? [String: String] ?? [:]
            var actions = [String: String]()
            var missing = [(ArtworkStore, [ArtworkKey], URL)]()
            func section(_ title: String, _ films: [Film]) throws -> HomeShelf.Section {
                let items = try films.map { film in
                    let digest = Self.key(film, profile: plan.profile)
                    let token = previous.first { $0.value == digest }.flatMap { UUID(uuidString: $0.key) } ?? UUID()
                    actions[token.uuidString] = digest
                    let label = [film.name, film.episode].compactMap { $0 }.joined(separator: " · ")
                    let item = HomeShelf.Item(token: token, title: label, position: film.position,
                        duration: film.duration, artwork: UUID())
                    let keys = ArtworkKey.images(for: film, cinematic: true, hideSpoilers: plan.hideSpoilers)
                    let store = library.artwork(for: film)
                    let image = keys.lazy.compactMap { store?.cached($0) }.first
                    let url = directory.appendingPathComponent(item.imageName)
                    guard let picture = Self.picture(image, name: film.name) else { throw CocoaError(.fileWriteUnknown) }
                    try picture.write(to: url, options: .atomic)
                    if image == nil, let store, !plan.background { missing.append((store, keys, url)) }
                    return item
                }
                return HomeShelf.Section(title: locale.label(title), items: items)
            }
            do {
                try Task.checkCancellation()
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                let snapshot = try HomeShelf(sections: [
                    section("Continue Watching", plan.watching), section("For You", plan.suggestions)
                ])
                try snapshot.write(to: directory)
                defaults.set(actions, forKey: Self.aliases)
                let keep = Set(snapshot.sections.flatMap { $0.items.map(\.imageName) })
                for file in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    where file.pathExtension == "jpg" && !keep.contains(file.lastPathComponent) {
                    try? manager.removeItem(at: file)
                }
                TVTopShelfContentProvider.topShelfContentDidChange()
                status = .ready
                var changed = false
                for (store, keys, file) in missing {
                    try Task.checkCancellation()
                    guard let image = await store.image(keys) else { continue }
                    try Task.checkCancellation()
                    guard Self.allowed(library) else { return }
                    try? Self.picture(image, name: "")?.write(to: file, options: .atomic)
                    changed = true
                }
                if changed { TVTopShelfContentProvider.topShelfContentDidChange() }
            } catch is CancellationError {
                return
            } catch {
                status = .unavailable
                Self.clear(directory)
            }
        }

        private static func picture(_ image: CGImage?, name: String) -> Data? {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let size = CGSize(width: 800, height: 450)
            return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.84) { renderer in
                UIColor(white: 0.14, alpha: 1).setFill()
                renderer.fill(CGRect(origin: .zero, size: size))
                if let image {
                    let picture = UIImage(cgImage: image)
                    let scale = max(size.width / picture.size.width, size.height / picture.size.height)
                    let width = picture.size.width * scale
                    let height = picture.size.height * scale
                    picture.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
                } else {
                    let colours = [
                        UIColor(red: 0.24, green: 0.27, blue: 0.34, alpha: 1).cgColor,
                        UIColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 1).cgColor
                    ]
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: colours as CFArray, locations: nil) {
                        renderer.cgContext.drawLinearGradient(gradient, start: .zero,
                            end: CGPoint(x: size.width, y: size.height), options: [])
                    }
                    let style = NSMutableParagraphStyle()
                    style.alignment = .center
                    style.lineBreakMode = .byTruncatingTail
                    (name as NSString).draw(in: CGRect(x: 44, y: 190, width: 712, height: 70),
                        withAttributes: [.font: UIFont.systemFont(ofSize: 50, weight: .semibold),
                            .foregroundColor: UIColor.white, .paragraphStyle: style])
                }
            }
        }
    }
#endif
