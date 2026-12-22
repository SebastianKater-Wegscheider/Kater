import MediaCore
import SwiftUI

struct CloudSettingsLink: View {
    var body: some View {
        NavigationLink { CloudSettings() } label: {
            Label("iCloud", systemImage: "icloud")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension CloudFailure {
    var explanation: LocalizedStringKey {
        switch self {
        case .account: "Check your Apple Account. Review the profile again to resume."
        case .offline: "Offline. Your changes stay on this device until iCloud is available."
        case .storage: "iCloud storage is full. Free up space and try again."
        case .tooLarge: "This library is too large to sync. Your local copy is safe."
        case .locked: "This profile is locked. Choose an unprotected profile."
        case .changed: "Changes arrived during review. Check again before continuing."
        case .removed: "The iCloud copy was removed. Local data was kept."
        case .unavailable: "Couldn’t confirm the change. Check iCloud and try again."
        }
    }
}

extension CloudCategory {
    var title: LocalizedStringKey {
        switch self {
        case .sources: "Sources & Live TV"
        case .preferences: "Home & Playback"
        case .library: "Library"
        case .files: "File Progress"
        }
    }
}

struct CloudSettings: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    @State private var provider: Source?
    @State private var draft: CloudReview?
    @State private var confirming = false
    @State private var skipped = Set<String>()
    @State private var deleting = false
    @State private var stopping = false
    private var session: CloudSession { library.cloud }
    var setup = false

    var body: some View {
        Group {
            #if os(tvOS)
                HStack(alignment: .top, spacing: 80) {
                    summary.frame(maxWidth: 480).padding(.top, 60)
                    List { controls }.frame(maxWidth: 920)
                }
            #else
                Form {
                    Section { summary }
                    controls
                }.formStyle(.grouped)
            #endif
        }
        .navigationTitle("iCloud")
        .sheet(item: $provider, onDismiss: {
            if session.active { session.start(library, .refresh) }
        }) { source in
            SourcesView(initial: source, firstSetup: library.list(source).isEmpty)
        }
        .onChange(of: session.working) { _, working in
            guard !working else { return }
            if confirming {
                confirming = false
                if session.failure == nil || session.active { draft = nil }
            }
        }
        .onChange(of: session.directory == nil) { _, empty in if empty { draft = nil } }
        .confirmationDialog("Stop on This Device?", isPresented: $stopping, titleVisibility: .visible) {
            Button("Stop on This Device") { session.pause(library, accountChanged: false) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Local data stays here. Other devices keep syncing.") }
        .confirmationDialog("Delete from iCloud?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete from iCloud", role: .destructive) { session.start(library, .remove) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stop syncing this profile everywhere. Keep local copies on each device. Pending changes won’t be shared.")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                if library.profile == .primary { Text("Main Profile") }
                else { Text(verbatim: library.profile.name).privacySensitive() }
            } icon: { Image(systemName: "icloud").foregroundStyle(Color.accentColor) }
                .font(.headline)
            if let draft {
                Text("Review before syncing").font(.title3.bold())
                Text(verbatim: draft.profile.name).privacySensitive()
            } else if session.active {
                if let date = session.link?.lastSuccess {
                    Text("Last sync \(date, style: .relative) ago")
                }
                Text("Changes pending: \(session.pending)")
            } else {
                Text("Bring your choices to another device. Check iCloud before deciding what to share.")
            }
            Text("Passwords, PINs, media and downloads stay on this device.")
                .font(.callout).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var controls: some View {
        if library.profile.protected {
            Text(CloudFailure.locked.explanation)
        } else if playback.choice != nil {
            Text("Finish playback to review sync.")
        } else {
            if let error = session.failure { Text(error.explanation) }
            if session.working { ProgressView("Checking iCloud…") }
            if !session.loaded {
                if session.failure != nil {
                    Button("Retry") { Task { await session.run(library, playback: playback) } }
                }
            } else if session.link?.removing == true && session.active {
                Text("Deletion hasn’t been confirmed. Sync is paused.")
                Button("Check Removal") { session.start(library, .remove) }.disabled(session.working)
            } else if let draft {
                selection(draft)
            } else if session.active {
                status
            } else {
                start
            }
        }
    }

    @ViewBuilder private var start: some View {
        if session.removed { Text("The iCloud copy was removed. Local data was kept.") }
        if let directory = session.directory {
            Section("Choose a Profile") {
                if directory.profiles.isEmpty { Text("No Kater profiles in iCloud yet.") }
                if session.candidates.count < directory.profiles.count { Text(CloudFailure.locked.explanation) }
                ForEach(session.candidates) { profile in
                    Button { draft = session.review(library, profile: profile) } label: {
                        Text(verbatim: profile.name + " · " + profile.id.uuidString.prefix(4)).privacySensitive()
                    }
                }
                Button("Create a New iCloud Copy") {
                    draft = session.review(library, profile: CloudProfile(name: library.profile.name))
                }
            }
        }
        Button("Check iCloud") { session.start(library, .preview) }
            .disabled(session.working || !library.readyForCloud)
        if setup { Button("Set Up Manually") { dismiss() } }
    }

    @ViewBuilder private var status: some View {
        if let profile = session.current, let link = session.link, link.categories.contains(.sources) {
            let local = library.cloudSnapshot(profile, link: link)
            Section("Sources") {
                if !local.matches.isEmpty {
                    Button("Watch Now") { dismiss() }
                }
                ForEach(profile.connections, id: \.scope) { entry in
                    if let id = local.matches[entry.scope], let account = library.connections[id] {
                        Label(account.name ?? entry.name, systemImage: "checkmark.circle")
                    } else if local.ambiguous[entry.scope] != nil {
                        Button("Review Connections") { draft = session.review(library, profile: profile) }
                    } else {
                        Button("Sign in to \(entry.name)") { provider = entry.source }
                    }
                }
                if !profile.connections.isEmpty {
                    Text("Sign in on this device. You can finish other sources later in Settings.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section {
            if session.conflicts > 0 { Text("Choices to review: \(session.conflicts)") }
            if session.unavailable > 0 {
                Text("Unavailable items: \(session.unavailable)")
                Text("Reconnect missing sources to see unavailable items.")
            }
            if let profile = session.current {
                Button("Manage Selection") { draft = session.review(library, profile: profile) }
            }
            Button("Sync Now") { session.start(library, .refresh) }
        }.disabled(session.working)
        Section("Manage Sync") {
            Button("Stop on This Device") { stopping = true }
            Button("Delete from iCloud", role: .destructive) { deleting = true }
        }.disabled(session.working)
    }

    @ViewBuilder private func selection(_ review: CloudReview) -> some View {
        Section("Choose What to Sync") {
            ForEach(CloudCategory.allCases, id: \.self) { category in
                if category != .files || session.active {
                    Toggle(category.title, isOn: Binding(get: { review.link.categories.contains(category) }, set: { on in
                        var next = review
                        if on { next.link.categories.insert(category) }
                        else { next.link.categories.remove(category) }
                        next.snapshot = library.cloudSnapshot(review.profile, link: next.link)
                        draft = next
                    }))
                }
            }
        }
        if let plan = review.plan {
            if review.link.categories.contains(.sources) {
                Section("Sources") {
                    let entries = plan.result.connections
                    let matched = entries.filter { review.snapshot.matches[$0.scope] != nil }
                    let stars = plan.result.records.filter { $0.key.kind == .star && $0.value.value != nil }
                    Text("Favourite channels: \(stars.count)")
                    Text("Already connected: \(matched.count)")
                    ForEach(entries, id: \.scope) { entry in
                        if review.snapshot.matches[entry.scope] == nil {
                            Text("Sign in to \(entry.name)")
                        }
                    }
                    ForEach(review.snapshot.ambiguous.keys.filter { !skipped.contains($0) }.sorted(), id: \.self) { scope in
                        Text("Choose the matching connection or skip it for now.")
                        ForEach(review.snapshot.ambiguous[scope] ?? [], id: \.self) { id in
                            if let account = library.connections[id] {
                                Button {
                                    var next = review
                                    next.link.bindings[scope] = id
                                    next.snapshot = library.cloudSnapshot(review.profile, link: next.link)
                                    draft = next
                                } label: {
                                    Text(verbatim: (account.name ?? account.source.rawValue) + " · " + id.uuidString.prefix(4))
                                }
                            }
                        }
                        Button("Skip") { skipped.insert(scope) }
                    }
                    Text("Temporary sessions, Audiobookshelf and protected links stay here. Reconnect them manually.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if review.link.categories.contains(.library) {
                Section("Library") {
                    let saved = plan.result.records.filter { $0.key.kind == .saved && $0.value.value != nil }
                    let groups = plan.result.records.filter { $0.key.kind == .collection && $0.value.value != nil }
                    Text("Saved titles: \(saved.count)")
                    Text("Collections: \(groups.count)")
                    if !plan.unavailable.isEmpty {
                        Text("Reconnect missing sources to see unavailable items.")
                    }
                }
            }
            if review.link.categories.contains(.files) {
                CloudFileReview(review: review) { draft = $0 }
            }
            CloudOtherChoices(review: review) { key, choice in draft?.choices[key] = choice }
            if review.link.categories.contains(.preferences) {
                CloudPreferenceReview(review: review) { key, choice in draft?.choices[key] = choice }
            }
            Section {
                Text("Changes to upload: \(plan.uploads.count)")
                if !review.link.categories.isEmpty {
                    Button(session.active ? "Save Selection" : "Turn On Sync") {
                        confirming = true
                        session.start(library, .confirm(review))
                    }
                    .buttonStyle(.borderedProminent)
                    #if os(macOS)
                        .keyboardShortcut(.defaultAction)
                    #endif
                }
                Button("Cancel", role: .cancel) { draft = nil }
            }.disabled(session.working || !library.readyForCloud)
        }
    }
}

private extension CloudProfile {
    var connections: [(scope: String, source: Source, name: String)] {
        records.compactMap { key, record -> (scope: String, source: Source, name: String)? in
            guard key.kind == .connection, case .source(let source) = record.value else { return nil }
            return (key.scope, source, source.rawValue + " · " + key.scope.prefix(4))
        }.sorted { $0.name < $1.name }
    }
}

struct CloudSetupButton: View {
    @Environment(Library.self) private var library
    var body: some View {
        if library.cloud.enabled {
            Button("Set Up from iCloud", systemImage: "icloud") { library.settingUpCloud = true }
                .accessibilityIdentifier("welcome.icloud")
        }
    }
}
