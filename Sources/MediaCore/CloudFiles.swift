import Foundation

extension CloudSnapshot {
    /// A folder ID only exists in the local link. The other device must
    /// explicitly map its own authorised location to the random cloud scope.
    public mutating func readFolder(_ folder: FileLibrary, scope: String, profile: CloudProfile) {
        #if os(tvOS)
            guard folder.share != nil || folder.webDAV != nil else { return }
        #endif
        guard UUID(uuidString: scope) != nil, !folders.values.contains(folder.id) else { return }
        folders[scope] = folder.id
        set(CloudKey(.folder, scope), .marked)
        for video in folder.index.videos where video.link == nil {
            let key = CloudKey(.position, scope, profile.token(video.id))
            let seconds = folder.index.choices[video.id]?.seconds ?? 0
            guard seconds.isFinite, seconds >= 0 else { continue }
            addresses[key] = video.id
            if seconds > 0 { set(key, .position(seconds)) }
            else if profile.records[key] != nil { set(key, nil) }
        }
    }
}

extension CloudPlan {
    public func applyPositions(snapshot: CloudSnapshot, folder: inout FileLibrary) -> Bool {
        var changed = false
        for (key, record) in applied where key.kind == .position && !uploads.contains(key)
            && snapshot.folders[key.scope] == folder.id && snapshot.values[key] != record.value {
            guard let video = snapshot.addresses[key] else { continue }
            let seconds: Double
            if case .position(let time) = record.value, time.isFinite, time >= 0 { seconds = time }
            else if record.value == nil { seconds = 0 }
            else { continue }
            folder.index.choices[video, default: .init()].seconds = seconds
            changed = true
        }
        return changed
    }
}
