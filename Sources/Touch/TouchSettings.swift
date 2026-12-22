// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchSettings: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        Form {
            Section {
                NavigationLink("Profiles") { TouchProfiles(locked: false) }
                NavigationLink("Sources") { TouchSources() }
                NavigationLink("Language") { LanguageSettings() }
                NavigationLink("Home & Search") { BrowseSettings() }
                    .accessibilityIdentifier("touch.browse")
                NavigationLink("Playback") { PlaybackSettings().background(TouchBackTitle()) }
                    .accessibilityIdentifier("touch.playback")
                NavigationLink("Trakt") { TraktSettings(session: library.trakt) }
                    .accessibilityIdentifier("touch.trakt")
            }
            if !library.hiddenFilms.isEmpty {
                Section("Hidden") {
                    ForEach(library.hiddenFilms) { film in
                        Button {
                            library.hide(film, hidden: false)
                        } label: { Label(film.name, systemImage: "eye") }
                    }
                }
            }
            Section {
                ReportButton()
            }
        }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .background(TouchBackTitle())
    }
}

// UIKit can replace a long title with "Back" in the device language.
// Supply the compact label on the source item and keep the native pop gesture.
private struct TouchBackTitle: UIViewControllerRepresentable {
    @Environment(\.locale) private var locale

    final class LabelController: UIViewController {
        var label = ""

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyLabel()
        }

        func applyLabel() {
            var item = parent
            while let controller = item {
                if controller.parent is UINavigationController {
                    controller.navigationItem.backButtonTitle = label
                    return
                }
                item = controller.parent
            }
        }
    }

    func makeUIViewController(context: Context) -> LabelController {
        let controller = LabelController()
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: LabelController, context: Context) {
        controller.label = locale.label("Back")
        controller.applyLabel()
    }
}

struct TouchProfiles: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @Environment(\.dismiss) private var dismiss
    let locked: Bool
    @State private var pin = ""
    @State private var issue: String?
    @State private var working = false

    var body: some View {
        Form {
            if let issue { Text(verbatim: issue) }
            if library.profiles.contains(where: \.protected) {
                SecureField("PIN", text: $pin).keyboardType(.numberPad)
            }
            ForEach(library.profiles) { profile in
                Button {
                    working = true
                    Task {
                        defer { pin = ""; working = false }
                        do {
                            try await library.switchProfile(to: profile, pin: pin, playback: playback)
                            if !locked { dismiss() }
                        } catch { issue = touchMessage(error) }
                    }
                } label: {
                    HStack {
                        Text(verbatim: profile.name)
                        Spacer()
                        if profile.protected { Image(systemName: "lock") }
                        if !locked && profile.id == library.profile.id { Image(systemName: "checkmark") }
                    }.frame(minHeight: 44)
                }.disabled(working)
            }
            if !locked {
                NavigationLink("Edit Profile") { TouchEditProfile(existing: true) }
                NavigationLink("Add Profile") { TouchEditProfile(existing: false) }
            }
        }.navigationTitle("Profiles")
    }
}

private struct TouchEditProfile: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let existing: Bool
    @State private var name = ""
    @State private var current = ""
    @State private var pin = ""
    @State private var issue: String?

    var body: some View {
        Form {
            TextField("Name", text: $name)
            if existing && library.profile.protected {
                SecureField("Current PIN", text: $current).keyboardType(.numberPad)
            }
            SecureField("New PIN (optional)", text: $pin).keyboardType(.numberPad)
            if let issue { Text(verbatim: issue) }
            Button("Save") {
                Task {
                    do {
                        try await library.editProfile(existing: existing, name: name, currentPIN: current, pin: pin)
                        dismiss()
                    } catch { issue = touchMessage(error) }
                }
            }.disabled(name.isEmpty)
        }
        .onAppear { if existing { name = library.profile.name } }
        .navigationTitle("Profiles")
    }
}
