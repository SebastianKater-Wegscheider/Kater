import MediaCore
import SwiftUI

struct CloudPreferenceReview: View {
    @Environment(\.locale) private var locale
    let review: CloudReview
    let choose: (CloudKey, CloudPlan.Choice) -> Void

    private func title(_ field: ConfigurationSnapshot.Preference) -> LocalizedStringKey {
        switch field {
        case .audio: "Audio"
        case .subtitles: "Subtitles"
        case .rows: "Home"
        case .search: "Default Search Focus"
        case .autoplay: "Autoplay"
        default: "Settings"
        }
    }

    private func display(_ value: CloudValue?) -> String {
        guard case .preference(let choice) = value else { return locale.label("Default") }
        switch choice {
        case .toggle(let flag): return flag ? locale.label("On") : locale.label("Off")
        case .text(let text):
            switch text {
            case "original": return locale.label("Original")
            case "forced": return locale.label("Forced only")
            case "server": return locale.label("Jellyfin default")
            case "off": return locale.label("Off")
            case "": return locale.label("Default")
            default:
                if text.count == 2 { return locale.localizedString(forLanguageCode: text) ?? text }
                return text.split(separator: "|").map { locale.label(String($0)) }.joined(separator: " → ")
            }
        }
    }

    var body: some View {
        let initial = try? CloudPlan(local: review.snapshot, remote: review.profile,
            link: review.link, device: CloudSession.device)
        Section("Home & Playback") {
            ForEach(CloudKey.preferences, id: \.self) { field in
                let key = CloudKey.preference(field)
                let local = review.snapshot.values[key]
                let incoming = review.profile.records[key]
                if initial?.conflicts.contains(key) == true {
                    Text(title(field)).font(.headline)
                    Button { choose(key, .local) } label: {
                        Label("This device · \(display(local))", systemImage: review.choices[key] == .local ? "checkmark.circle.fill" : "circle")
                    }
                    Button { choose(key, .remote) } label: {
                        let source = incoming?.device.rawValue ?? "iCloud"
                        Label("\(source) · \(display(incoming?.value))", systemImage: review.choices[key] == .remote ? "checkmark.circle.fill" : "circle")
                    }
                } else if let value = initial?.result.records[key]?.value {
                    LabeledContent(title(field), value: display(value))
                }
            }
            Text("App language and device controls stay here. Unresolved choices keep their local values.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct CloudOtherChoices: View {
    let review: CloudReview
    let choose: (CloudKey, CloudPlan.Choice) -> Void

    private func describe(_ value: CloudValue?) -> Text {
        switch value {
        case .collection(let group): Text(verbatim: group.name)
        case .correction(.separate): Text("Keep Separate")
        case .correction(.group): Text("Linked titles")
        case .label(let name): Text(verbatim: name)
        case .order(let ids): Text("Groups: \(ids.count)")
        case .marked: Text("On")
        default: Text("Removed")
        }
    }

    var body: some View {
        let initial = try? CloudPlan(local: review.snapshot, remote: review.profile,
            link: review.link, device: CloudSession.device)
        let keys = (initial?.conflicts ?? []).filter {
            $0.kind.category == .library || $0.kind.category == .sources
        }.sorted { ($0.scope, $0.item, $0.kind.rawValue) < ($1.scope, $1.item, $1.kind.rawValue) }
        ForEach(keys, id: \.self) { key in
            Section(key.kind.category.title) {
                Button { choose(key, .local) } label: {
                    LabeledContent("This Device") { describe(review.snapshot.values[key]) }
                }
                Button { choose(key, .remote) } label: {
                    LabeledContent("iCloud") { describe(review.profile.records[key]?.value) }
                }
                if let choice = review.choices[key] {
                    Label(choice == .local ? "This Device" : "iCloud", systemImage: "checkmark")
                }
            }
        }
    }
}
