import MediaCore
import SwiftUI

@MainActor
extension Playback {
    func reportSnapshot(library: Library) -> PlaybackReport {
        let route: PlaybackReport.Route
        if let ticket {
            route = ticket.direct ? .direct : .transcode
        } else if case .channel(let station, _) = choice {
            route = station.requiresRelay ? .relay : .live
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
            missingGuides: Set(library.shelves.compactMap { $1.guideFailed ? $0 : nil }),
            pending: reportFailed || library.history?.positions.isEmpty == false)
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
