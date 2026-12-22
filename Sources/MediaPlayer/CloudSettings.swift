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
    @State private var draft: CloudReview?
    @State private var confirming = false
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
        Section {
            if session.conflicts > 0 { Text("Choices to review: \(session.conflicts)") }
            if session.unavailable > 0 { Text("Unavailable items: \(session.unavailable)") }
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
                        if on { draft?.link.categories.insert(category) }
                        else { draft?.link.categories.remove(category) }
                    }))
                }
            }
        }
        if let plan = review.plan {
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
