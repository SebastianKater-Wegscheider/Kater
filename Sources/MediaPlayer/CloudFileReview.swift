import MediaCore
import SwiftUI

struct CloudFileReview: View {
    @Environment(Library.self) private var library
    @State private var browse = false
    let review: CloudReview
    let update: (CloudReview) -> Void

    private var scopes: [String] {
        let known = review.profile.records.keys.filter { $0.kind == .folder }.map(\.scope)
        return Set(known).union(review.link.folders.keys).sorted()
    }

    private func bind(_ scope: String, to id: UUID?) {
        var next = review
        next.link.folders[scope] = id
        next.snapshot = library.cloudSnapshot(next.profile, link: next.link)
        next.choices = next.choices.filter { $0.key.scope != scope }
        update(next)
    }

    private func time(_ value: CloudValue?) -> String {
        guard case .position(let seconds) = value, seconds.isFinite, seconds >= 0, seconds < 1e10 else { return "00:00" }
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    @ViewBuilder private func positions(_ folder: FileLibrary, scope: String) -> some View {
        let initial = try? CloudPlan(local: review.snapshot, remote: review.profile,
            link: review.link, device: CloudSession.device)
        let keys = (initial?.conflicts ?? []).filter { $0.kind == .position && $0.scope == scope }
        ForEach(keys.sorted { $0.item < $1.item }, id: \.self) { key in
            if let id = review.snapshot.addresses[key], let video = folder.index.videos.first(where: { $0.id == id }) {
                Text(verbatim: video.title).font(.headline).privacySensitive()
                let local = time(review.snapshot.values[key])
                let other = time(review.profile.records[key]?.value)
                let device = review.profile.records[key]?.device.rawValue ?? "iCloud"
                Button {
                    var next = review
                    next.choices[key] = .local
                    update(next)
                } label: {
                    Label("This device · \(local)", systemImage: review.choices[key] == .local ? "checkmark.circle.fill" : "circle")
                }
                Button {
                    var next = review
                    next.choices[key] = .remote
                    update(next)
                } label: {
                    Label("\(device) · \(other)", systemImage: review.choices[key] == .remote ? "checkmark.circle.fill" : "circle")
                }
                Button("Decide Later") {
                    var next = review
                    next.choices[key] = nil
                    update(next)
                }
            }
        }
    }

    var body: some View {
        Section("Files & Progress") {
            Text("Choose a folder on this device. Only matching editions share progress. Files and paths stay here.")
            ForEach(scopes, id: \.self) { scope in
                let token = String(scope.prefix(4))
                if let folder = library.fileLibraries.first(where: { $0.id == review.link.folders[scope] }) {
                    Text(verbatim: folder.name + " · " + token).privacySensitive()
                    let missing = review.profile.records.keys.filter {
                        $0.kind == .position && $0.scope == scope && review.snapshot.addresses[$0] == nil
                    }
                    if !missing.isEmpty { Text("Unavailable or different editions: \(missing.count)") }
                    positions(folder, scope: scope)
                    Button("Disconnect Folder") { bind(scope, to: nil) }
                } else {
                    Text("Choose a folder for \(token) or skip it for now.")
                    ForEach(library.fileLibraries.filter { !review.link.folders.values.contains($0.id) }) { folder in
                        Button { bind(scope, to: folder.id) } label: { Text(verbatim: folder.name).privacySensitive() }
                    }
                }
            }
            ForEach(library.fileLibraries.filter { !review.link.folders.values.contains($0.id) }) { folder in
                Button("Share progress for \(folder.name)") { bind(UUID().uuidString, to: folder.id) }
                    .privacySensitive()
            }
            Button("Files & Folders") { browse = true }
                .sheet(isPresented: $browse) { FilesBrowser(dropped: nil) }
        }
    }
}
