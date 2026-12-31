import MediaCore
import SwiftUI

@MainActor
extension Playback {
    func reportSnapshot(library: Library) -> PlaybackReport {
        let route: PlaybackReport.Route
        if let ticket {
            route = ticket.route
        } else if choice?.isLive == true {
            route = liveRoute
        } else {
            route = choice == nil ? .none : .opening
        }
        let state: PlaybackReport.State
        if choice == nil {
            state = .idle
        } else if issue != nil {
            state = .failed
        } else if reconnecting {
            state = .reconnecting
        } else if !ready {
            state = .opening
        } else {
            state = paused ? .paused : .playing
        }
        return PlaybackReport(
            route: route, state: state, issue: issue,
            connected: Set(library.accounts.keys), issues: library.issues,
            missingGuides: Set(library.ordered.compactMap { library.libraries[$0.id]?.guideFailed == true ? $0.source : nil }),
            pending: reportFailed || library.journals.values.contains { !$0.positions.isEmpty },
            engine: ticket?.engine ?? (route == .transport ? .mpv : route == .live || route == .relay ? .avPlayer : nil),
            recovery: recovery)
    }
}

#if os(macOS)
    struct ReportView: View {
        @Environment(\.dismiss) private var dismiss
        @State private var copied = false
        let report: PlaybackReport

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Label("Playback Report", systemImage: "doc.text.magnifyingglass").font(.title2.bold())
                Text("Review the details below before copying. Nothing is sent automatically.")
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(report.text).font(.body.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 190)
                    .padding(14).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                Text(
                    "If you share the report, describe what you tried and what happened. Leave out personal details, links and passwords."
                )
                .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(report.text, forType: .string)
                    } label: {
                        Label(copied ? "Copied" : "Copy Report", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 520)
        }
    }
#endif

#if os(iOS) || os(tvOS)
    struct ReportButton: View {
        #if os(iOS)
            @Environment(\.colorScheme) private var appearance
        #endif
        #if KATER_IOS15
        @EnvironmentObject private var playback: Playback
        #else
        @Environment(Playback.self) private var playback
        #endif
        #if KATER_IOS15
        @EnvironmentObject private var library: Library
        #else
        @Environment(Library.self) private var library
        #endif
        #if os(tvOS)
            var fullWidth = false
        #endif
        @State private var displayed: Snapshot?

        private struct Snapshot: Identifiable {
            let id = UUID()
            let report: PlaybackReport
        }

        var body: some View {
            Button {
                displayed = Snapshot(report: playback.reportSnapshot(library: library))
            } label: {
                Label("Playback Report", systemImage: "doc.text.magnifyingglass")
                    #if os(tvOS)
                        .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
                    #endif
            }
            #if os(tvOS)
                .fullScreenCover(item: $displayed) { item in ReportView(report: item.report) }
            #else
                .sheet(item: $displayed) { item in
                    // The player can be dark even when the system sheet would be light.
                    ReportView(report: item.report).preferredColorScheme(appearance)
                }
            #endif
        }
    }

    private struct ReportView: View {
        @Environment(\.dismiss) private var dismiss
        @State private var copied = false
        let report: PlaybackReport

        private var privacy: some View {
            Text("These details stay on this device. Nothing is sent automatically.")
        }

        private var details: some View {
            Text(report.text)
                .font(.callout.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                #if os(iOS)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                #else
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                #endif
        }

        private var guidance: some View {
            Text(
                "When reporting a problem, include what you tried and what happened. Leave out passwords, account names and links."
            )
            .font(.callout)
        }

        #if os(tvOS)
            @FocusState private var reading: Bool
            @FocusState private var currentLine: Int?

            private var outline: some View {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.primary, lineWidth: 3)
            }

            var body: some View {
                VStack(spacing: 28) {
                    Text("Playback Report").font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("report.title")
                    privacy.font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .accessibilityIdentifier("report.privacy")
                    ViewThatFits(in: .vertical) {
                        details.fixedSize(horizontal: false, vertical: true)
                            .overlay { if reading { outline } }
                            .focusable().focused($reading)
                        // Keep both ends reachable when the report exceeds one screen.
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(report.text.split(separator: "\n").enumerated()), id: \.offset) { index, line in
                                    Text(verbatim: String(line))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .overlay { if currentLine == index { outline } }
                                        .focusable().focused($currentLine, equals: index)
                                }
                            }.font(.callout.monospaced()).padding(8)
                        }
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                    }
                    guidance.foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 1200)
                    Button("Done") { dismiss() }.playbackButtonStyle()
                }
                .frame(maxWidth: 1400)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .preferredColorScheme(.dark)
                .background(Color.black.ignoresSafeArea())
                .onExitCommand { dismiss() }
            }
        #else
            var body: some View {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            privacy.fixedSize(horizontal: false, vertical: true)
                            details.textSelection(.enabled)
                            guidance.fixedSize(horizontal: false, vertical: true)
                            Button {
                                UIPasteboard.general.setItems(
                                    [["public.utf8-plain-text": report.text]],
                                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                                copied = true
                            } label: {
                                Label(
                                    copied ? "Copied" : "Copy Report", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(Color(uiColor: .systemBackground))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.primary)
                        }
                        .frame(maxWidth: 1050, alignment: .leading)
                        .padding(24)
                    }
                    .navigationTitle("Playback Report")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
                }
            }
        #endif
    }
#endif
