import MediaCore
import SwiftUI

private extension View {
    func cloudPrimaryAction() -> some View {
        buttonStyle(.borderedProminent)
            #if os(iOS)
                // Increase Contrast lightens the blue fill in Dark Mode.
                .foregroundStyle(Color(uiColor: .systemBackground))
            #endif
    }
}

struct CloudSettingsLink: View {
    #if os(tvOS)
        @State private var presenting = false
    #endif

    var body: some View {
        #if os(tvOS)
            Button { presenting = true } label: {
                Label("iCloud", systemImage: "icloud").frame(maxWidth: .infinity, alignment: .leading)
            }
            .fullScreenCover(isPresented: $presenting) {
                NavigationStack { CloudSettings() }
                    .preferredColorScheme(.dark)
                    .background(Color.black.ignoresSafeArea())
            }
        #else
            NavigationLink { CloudSettings() } label: {
                Label("iCloud", systemImage: "icloud")
            }
        #endif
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
    var icon: String {
        switch self {
        case .sources: "tv.fill"
        case .preferences: "house.fill"
        case .library: "bookmark.fill"
        case .files: "folder.fill"
        }
    }

    var tint: Color {
        switch self {
        case .sources: .indigo
        case .preferences: .orange
        case .library: .pink
        case .files: .blue
        }
    }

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
    private enum Focus: Hashable { case check, profile(UUID), confirm }
    @FocusState private var focus: Focus?
    @State private var provider: Source?
    @State private var draft: CloudReview?
    @State private var confirming = false
    @State private var skipped = Set<String>()
    @State private var deleting = false
    @State private var stopping = false
    private var session: CloudSession { library.cloud }
    var setup = false

    init(setup: Bool = false, review: CloudReview? = nil) {
        self.setup = setup
        _draft = State(initialValue: review)
    }

    var body: some View {
        Group {
            #if os(tvOS)
                HStack(alignment: .top, spacing: 80) {
                    VStack(spacing: 36) {
                        summary
                        reviewActions
                    }.frame(maxWidth: 510).padding(.top, 32)
                    List { controls }.frame(maxWidth: 920)
                }
            #else
                Form {
                    Section {
                        summary.frame(maxWidth: .infinity)
                    }
                    controls
                }
                .formStyle(.grouped)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if draft != nil {
                        reviewActions
                            .controlSize(.large)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(.regularMaterial)
                    }
                }
                #if os(macOS)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                #endif
            #endif
        }
        .navigationTitle("iCloud")
        #if os(tvOS)
            .onChange(of: draft != nil) { _, selected in
                if selected { focus = .confirm }
                else if let id = session.candidates.first?.id { focus = .profile(id) }
            }
            .onChange(of: session.directory != nil) { _, available in
                if available, let id = session.candidates.first?.id { focus = .profile(id) }
            }
            .onExitCommand {
                if draft != nil { draft = nil }
                else { dismiss() }
            }
        #endif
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
        VStack(spacing: 8) {
            Image(systemName: session.active && draft == nil ? "checkmark.icloud.fill" : "icloud.fill")
                .font(.largeTitle).foregroundStyle(.blue.gradient).accessibilityHidden(true)
            if draft != nil { Text("Review before syncing").font(.title2.bold()) }
            else { Text("iCloud").font(.title2.bold()) }
            Group {
                if library.profile == .primary { Text("Main Profile") }
                else { Text(verbatim: library.profile.name).privacySensitive() }
            }.font(.headline)
            if let draft {
                if draft.directory.profiles[draft.profile.id] != nil {
                    Text("Connect to \(draft.profile.name) in iCloud").privacySensitive()
                }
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
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 8)
        .fixedSize(horizontal: false, vertical: true)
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
                    .focused($focus, equals: .profile(profile.id))
                    .accessibilityIdentifier("cloud.profile")
                }
                Button("Create a New iCloud Copy") {
                    draft = session.review(library, profile: CloudProfile(name: library.profile.name))
                }
            }
        }
        Button("Check iCloud") { session.start(library, .preview) }
            .cloudPrimaryAction()
            .focused($focus, equals: .check)
            .accessibilityIdentifier("cloud.check")
            .disabled(session.working || !library.readyForCloud)
        if setup { Button("Set Up Manually") { dismiss() } }
    }

    @ViewBuilder private var status: some View {
        if let profile = session.current, let link = session.link, link.categories.contains(.sources), !profile.connections.isEmpty {
            let local = library.cloudSnapshot(profile, link: link)
            Section("Sources") {
                if !local.matches.isEmpty {
                    Button("Watch Now") { dismiss(); library.cloudWatch = UUID() }.cloudPrimaryAction()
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
            Button("Stop on This Device") { stopping = true }.accessibilityIdentifier("cloud.stop")
            Button("Delete from iCloud", role: .destructive) { deleting = true }
        }.disabled(session.working)
    }

    @ViewBuilder private func selection(_ review: CloudReview) -> some View {
        Section("Choose What to Sync") {
            ForEach(CloudCategory.allCases, id: \.self) { category in
                if category != .files || session.active {
                    Toggle(isOn: Binding(get: { review.link.categories.contains(category) }, set: { on in
                        var next = review
                        if on { next.link.categories.insert(category) }
                        else { next.link.categories.remove(category) }
                        next.snapshot = library.cloudSnapshot(review.profile, link: next.link)
                        draft = next
                    })) {
                        Label {
                            Text(category.title)
                        } icon: {
                            Image(systemName: category.icon).foregroundStyle(category.tint)
                        }
                    }
                }
            }
        }
        if let plan = review.plan {
            if review.link.categories.contains(.sources) {
                Section("Sources") {
                    let entries = plan.result.connections
                    let matched = entries.filter { review.snapshot.matches[$0.scope] != nil }
                    let stars = plan.result.records.filter { $0.key.kind == .star && $0.value.value != nil }
                    if !stars.isEmpty { Text("Favourite channels: \(stars.count)") }
                    if !matched.isEmpty { Text("Already connected: \(matched.count)") }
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
            if review.link.categories.contains(.library),
                plan.result.records.contains(where: { $0.key.kind.category == .library && $0.value.value != nil }) {
                Section("Library") {
                    let saved = plan.result.records.filter { $0.key.kind == .saved && $0.value.value != nil }
                    let groups = plan.result.records.filter { $0.key.kind == .collection && $0.value.value != nil }
                    if !saved.isEmpty { Text("Saved titles: \(saved.count)") }
                    if !groups.isEmpty { Text("Collections: \(groups.count)") }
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
        }
    }

    @ViewBuilder private var reviewActions: some View {
        if let review = draft, let plan = review.plan, playback.choice == nil, !library.profile.protected {
            VStack(spacing: 10) {
                Text("Changes to upload: \(plan.uploads.count)").font(.callout)
                if !review.link.categories.isEmpty {
                    Button {
                        confirming = true
                        session.start(library, .confirm(review))
                    } label: {
                        Text(session.active ? "Save Selection" : "Turn On Sync")
                            .fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .focused($focus, equals: .confirm)
                    .accessibilityIdentifier("cloud.confirm")
                    .cloudPrimaryAction()
                    #if os(macOS)
                        .keyboardShortcut(.defaultAction)
                    #endif
                }
                Button("Cancel", role: .cancel) { draft = nil }
                    .accessibilityIdentifier("cloud.cancel")
                    #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                    #endif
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
