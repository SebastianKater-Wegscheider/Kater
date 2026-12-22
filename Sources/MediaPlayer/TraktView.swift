import MediaCore
import SwiftUI

extension TraktSession {
    var statusText: Text? {
        if case .throttled(let seconds) = issue {
            return Text("Trakt requested a pause. Try again in \(seconds) seconds.")
        }
        return message.map { Text(LocalizedStringKey($0)) }
    }
}

struct TraktRating: View {
    @Environment(\.locale) private var locale
    #if KATER_IOS15
    @ObservedObject var session: TraktSession
    #else
    let session: TraktSession
    #endif
    let title: TraktTitle
    let episode: String?

    var body: some View {
        Menu {
            ForEach((1...10).reversed(), id: \.self) { score in
                Button("\(score) / 10") { session.rate(title, value: score) }
            }
            Button("Remove Trakt Rating", role: .destructive) { session.rate(title, value: nil) }
        } label: {
            Label(locale.label("Rate on Trakt") + (episode.map { " · " + $0 } ?? ""), systemImage: "star")
        }
    }
}

struct TraktSettings: View {
    @Environment(\.locale) private var locale
    #if KATER_IOS15
    @ObservedObject var session: TraktSession
    #else
    let session: TraktSession
    #endif
    @State private var client = ""
    @State private var redirect = "urn:ietf:wg:oauth:2.0:oob"
    @State private var confirming = false
    @State private var discard = false

    var body: some View {
        Form {
            session.statusText?.font(.callout).accessibilityIdentifier("trakt.status")
            if session.linked {
                settings
                activity
                Section {
                    Button("Unlink Trakt", role: .destructive) { confirming = true }
                } footer: {
                    Text("Unlinking removes this profile’s access, cached activity and pending transfers. Existing history and ratings on Trakt remain there.")
                }
            } else {
                signIn
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("Trakt")
        .disabled(session.disconnecting)
        .confirmationDialog("Unlink Trakt and discard pending transfers?", isPresented: $confirming) {
            Button("Unlink Trakt", role: .destructive) { Task { await session.unlink() } }
        }
        .confirmationDialog("Cancel pending Trakt transfers?", isPresented: $discard) {
            Button("Discard Transfers", role: .destructive) { session.cancel() }
        } message: {
            Text("Trakt may already have received a request in progress. This does not delete remote activity.")
        }
        .onDisappear {
            if !session.linked { session.cancel() }
        }
    }

    private var signIn: some View {
        Section {
            if let code = session.code {
                Text("Open the address on a trusted device and enter the code.")
                Text(verbatim: code.url.absoluteString)
                Text(verbatim: code.display).font(.title.monospaced()).privacySensitive()
                    .accessibilityLabel(code.display.map(String.init).joined(separator: " "))
                    .accessibilityIdentifier("trakt.activation")
                #if !os(tvOS)
                    Link("Open Trakt", destination: code.url)
                #endif
            } else {
                ConnectionField("Client ID", text: $client, prompt: "Trakt application client ID")
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    #endif
                ConnectionField("Redirect URI", text: $redirect, prompt: "Registered redirect URI")
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    #endif
                Text("Use a registered public client ID and its redirect URI. Never enter a client secret or a Trakt password here.")
                    .font(.footnote)
            }
            if session.working {
                ProgressView("Waiting for Trakt…")
                Button("Cancel Sign-In") { session.cancel() }
            } else {
                Button("Get Trakt Code") {
                    session.link(clientID: client, redirectURI: redirect)
                }.disabled(client.isEmpty || redirect.isEmpty)
            }
        } header: {
            Text("Connect this profile")
        } footer: {
            Text("A linked profile can read Trakt activity and rate identified titles. Automatic sharing starts off. Credentials and pending transfers are encrypted on this device.")
        }
    }

    @ViewBuilder private var settings: some View {
        Section {
            Toggle("Share Playback and History", isOn: Binding(
                get: { session.sharing }, set: { session.setSharing($0, local: false) }))
            #if !os(tvOS)
                if session.sharing {
                    Toggle("Include Identified Local Files", isOn: Binding(
                        get: { session.includesLocal }, set: { session.setSharing(true, local: $0) }))
                }
            #endif
        } footer: {
            Text("Send public media IDs, episode numbers, playback percentages and watch times for identified titles from remembered servers, including downloaded copies. Local folders and WebDAV require the second switch. Live TV stays private. Turning sharing off discards pending playback transfers.")
        }
        if session.pending > 0 {
            Section("Pending transfers") {
                LabeledContent("Waiting", value: String(session.pending))
                if session.awaitingReview > 0 {
                    LabeledContent("Needs review", value: String(session.awaitingReview))
                    Text("Retry checks unconfirmed activity before clearing it. Transfers with unknown delivery status are never posted a second time.")
                        .font(.footnote)
                    Button("Discard Unconfirmed Transfers", role: .destructive) {
                        session.discardUnconfirmed()
                    }.disabled(session.working)
                }
                Button("Retry Transfers") { session.retry(review: true) }.disabled(session.working)
                Button("Cancel Pending Transfers", role: .destructive) { discard = true }
            }
        }
    }

    private var activity: some View {
        Section {
            ForEach(TraktList.allCases, id: \.self) { list in
                Button(LocalizedStringKey(list.rawValue)) { session.load(list) }.disabled(session.working)
            }
            if session.working { ProgressView(session.reading ? "Loading activity…" : "Syncing…") }
            if let list = session.selectedList {
                Text(verbatim: locale.label(list.rawValue) + " · " + String(session.page)).font(.headline)
                if session.activity.isEmpty { Text("No activity on this page.") }
                ForEach(session.activity) { row in
                    VStack(alignment: .leading) {
                        Text(verbatim: row.title)
                        if let date = row.date { Text(date, style: .date).font(.footnote) }
                        if let rating = row.rating { Text("\(rating) / 10").monospacedDigit() }
                        if let value = row.progress { ProgressView(value: value, total: 100) { Text("\(Int(value))%") } }
                    }
                }
                if session.page > 1 {
                    Button("Previous Page") { session.load(list, page: session.page - 1) }.disabled(session.working)
                }
                if !session.activity.isEmpty {
                    Button("Next Page") { session.load(list, page: session.page + 1) }.disabled(session.working)
                }
            }
        } header: {
            Text("View Trakt activity")
        } footer: {
            Text("Trakt activity is shown separately. Each media server controls its own resume points and watched status. Use Rate on Trakt in the title menu or Playback Info to send a personal rating.")
        }
    }
}
