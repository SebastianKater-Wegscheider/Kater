// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchSettings: View {
    @AppStorage(ViewingPreferences.audio) private var audio = "original"
    @AppStorage(ViewingPreferences.subtitles) private var subtitles = "server"
    @AppStorage(ViewingPreferences.transcoding) private var policy = TranscodingPolicy.never.rawValue
    @AppStorage(ViewingPreferences.autoplay) private var autoplay = ViewingPreferences.autoplayByDefault
    @AppStorage(ViewingPreferences.smartResume) private var resume = false
    @AppStorage(ViewingPreferences.bitrate) private var bitrate = 0

    var body: some View {
        Form {
            Section {
                NavigationLink("Profiles") { TouchProfiles(locked: false) }
                NavigationLink("Sources") { TouchSources() }
                NavigationLink("Language") { LanguageSettings() }
            }
            Section("Playback") {
                Picker("Audio", selection: $audio) {
                    Text("Original").tag("original")
                    languages
                }
                Picker("Subtitles", selection: $subtitles) {
                    Text("Server default").tag("server")
                    Text("Off").tag("off")
                    Text("Forced only").tag("forced")
                    languages
                }
                Picker("Conversion", selection: $policy) {
                    Text("Direct only").tag(TranscodingPolicy.directOnly.rawValue)
                    Text("Never").tag(TranscodingPolicy.never.rawValue)
                    Text("Audio Only").tag(TranscodingPolicy.audioOnly.rawValue)
                    Text("When Needed").tag(TranscodingPolicy.whenNeeded.rawValue)
                }
                Picker("Maximum bitrate", selection: $bitrate) {
                    Text("Unlimited").tag(0)
                    ForEach([2, 4, 8, 12, 20], id: \.self) { value in
                        Text(verbatim: "\(value) Mbit/s").tag(value * 1_000_000)
                    }
                }
                Toggle("Autoplay", isOn: $autoplay)
                Toggle("Smart Resume", isOn: $resume)
            }
        }.navigationTitle("Settings")
    }

    private var languages: some View {
        ForEach(ViewingPreferences.languages, id: \.self) { code in
            Text(verbatim: Languages.name(code)).tag(code)
        }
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
