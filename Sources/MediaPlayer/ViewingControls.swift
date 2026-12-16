import MediaCore
import SwiftUI

struct QueueActions: View {
    @Environment(Playback.self) private var playback
    let film: Film

    var body: some View {
        if film.id != playback.choice?.filmID {
            Button {
                playback.queue.add(film, next: true)
            } label: {
                Label("Play Next", systemImage: "text.insert")
            }.accessibilityIdentifier("queue.next")
            if playback.queue.items.contains(where: { $0.id == film.id }) {
                Button("Remove from Queue") { playback.queue.remove(film.id) }
            } else {
                Button {
                    playback.queue.add(film)
                } label: {
                    Label("Add to Queue", systemImage: "text.append")
                }.accessibilityIdentifier("queue.add")
            }
        }
    }
}

struct QueueButton: View {
    @Environment(Playback.self) private var playback
    @State private var show = false

    var body: some View {
        Group {
            if !playback.queue.items.isEmpty {
                Button { show = true } label: {
                    Label("Play Queue (\(playback.queue.items.count))", systemImage: "list.bullet")
                }.accessibilityIdentifier("queue.open")
            }
        }
        .sheet(isPresented: $show) { ViewingSheet(panel: .queue) }
    }
}

enum ViewingPanel: String, Identifiable {
    case queue, settings
    var id: String { rawValue }
}

struct ViewingSheet: View {
    let panel: ViewingPanel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                switch panel {
                case .settings: PlaybackSettings()
                case .queue: QueueList()
                }
            }
            #if os(tvOS)
                .onExitCommand { dismiss() }
            #else
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
        }
        #if os(macOS)
            .frame(minWidth: 480, idealWidth: 550, minHeight: 450, idealHeight: 600)
        #endif
    }
}

private struct QueueList: View {
    @Environment(Playback.self) private var playback
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = playback.queue.items
        List {
            if items.isEmpty {
                Text("Use Play Next or Add to Queue on a movie or episode.").foregroundStyle(.secondary)
            } else {
                Section {
                    Button { playback.queue.shuffle() } label: {
                        Label("Shuffle Queue", systemImage: "shuffle")
                    }.disabled(items.count < 2)
                    Button("Clear Queue", role: .destructive) { dismiss(); playback.queue.clear() }
                }
                Section("Up Next") {
                    ForEach(items) { film in
                        Menu {
                            Button("Play Now") {
                                guard let account = library.account(for: film),
                                    film.id.hasPrefix(account.id.uuidString + "/") else { return }
                                dismiss()
                                playback.play(.film(film, account))
                            }
                            Button("Play Next") { playback.queue.add(film, next: true) }
                                .disabled(film.id == items.first?.id)
                            Button("Move Up") { playback.queue.move(film.id, by: -1) }
                                .disabled(film.id == items.first?.id)
                            Button("Move Down") { playback.queue.move(film.id, by: 1) }
                                .disabled(film.id == items.last?.id)
                            Button("Remove from Queue", role: .destructive) { playback.queue.remove(film.id) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(film.name).lineLimit(1)
                                Text(film.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Play Queue")
    }
}

struct ViewingMenu: View {
    @Environment(Playback.self) private var playback
    @Binding var panel: ViewingPanel?

    var body: some View {
        if playback.ticket != nil {
            Button { panel = .queue } label: { Label("Play Queue", systemImage: "list.bullet") }
                .accessibilityIdentifier("playback.queue")
        }
        Menu {
            if let date = playback.sleepDeadline {
                Text("Stops at \(date.formatted(date: .omitted, time: .shortened))")
            }
            Button("Off") { playback.setSleepTimer() }
            ForEach([15, 30, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { playback.setSleepTimer(minutes: minutes) }
            }
            if let film = playback.ticket?.item {
                Button(film.isEpisode ? "End of Episode" : "End of Movie") {
                    playback.setSleepTimer(atEnd: true)
                }
            }
        } label: {
            Label("Sleep Timer", systemImage: playback.sleepAtEnd || playback.sleepDeadline != nil ? "moon.fill" : "moon")
        }.accessibilityIdentifier("playback.sleep")
        Button { panel = .settings } label: { Label("Playback Settings", systemImage: "slider.horizontal.3") }
            .accessibilityIdentifier("playback.settings")
    }
}

struct FinishTime: View {
    @Environment(Playback.self) private var playback

    var body: some View {
        HStack(spacing: 10) {
            if let item = playback.ticket?.item,
                let left = ViewingRun.secondsLeft(duration: item.duration, position: playback.position, rate: playback.speed)
            {
                let time = Date.now.addingTimeInterval(left).formatted(date: .omitted, time: .shortened)
                Text("Finishes at \(time)").accessibilityIdentifier("playback.endTime")
            }
            if let date = playback.sleepDeadline {
                Label(date.formatted(date: .omitted, time: .shortened), systemImage: "moon.fill")
            } else if playback.sleepAtEnd {
                Label("Sleep at end", systemImage: "moon.fill")
            }
        }
        .font(.subheadline.monospacedDigit()).foregroundStyle(.white).shadow(radius: 3)
        .allowsHitTesting(false)
    }
}

struct CaptionStyleSettings: View {
    @AppStorage("caption.font") private var font = "system"
    @AppStorage("caption.size") private var size = "standard"
    @AppStorage("caption.color") private var color = "white"
    @AppStorage("caption.background") private var background = "black"
    @AppStorage("caption.position") private var position = "bottom"

    var body: some View {
        Section {
            StyledCaption(text: String(localized: "Subtitle preview"))
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 10))
            Picker("Font", selection: $font) {
                Text("System").tag("system")
                Text("Rounded").tag("rounded")
                Text("Serif").tag("serif")
                Text("Monospaced").tag("mono")
            }
            Picker("Size", selection: $size) {
                Text("Small").tag("small")
                Text("Standard").tag("standard")
                Text("Large").tag("large")
                Text("Extra Large").tag("extra")
            }
            Picker("Text Color", selection: $color) {
                Text("White").tag("white")
                Text("Yellow").tag("yellow")
                Text("Cyan").tag("cyan")
            }
            Picker("Background", selection: $background) {
                Text("Black").tag("black")
                Text("Translucent").tag("dim")
                Text("None").tag("none")
            }
            Picker("Position", selection: $position) {
                Text("Bottom").tag("bottom")
                Text("Raised").tag("raised")
                Text("Top").tag("top")
            }
        } header: {
            Text("Subtitle Appearance")
        } footer: {
            Text("Applies to text rendered by Kater. Playback Info saves timing adjustments for each file and track.")
        }
    }
}

struct StyledCaption: View {
    let text: String
    @AppStorage("caption.font") private var font = "system"
    @AppStorage("caption.size") private var size = "standard"
    @AppStorage("caption.color") private var color = "white"
    @AppStorage("caption.background") private var background = "black"

    private var style: Font.TextStyle {
        #if os(iOS)
            switch size {
            case "small": .subheadline
            case "large": .title2
            case "extra": .title
            default: .headline
            }
        #else
            switch size {
            case "small": .body
            case "large": .title
            case "extra": .largeTitle
            default: .title2
            }
        #endif
    }

    private var design: Font.Design {
        switch font {
        case "serif": .serif
        case "rounded": .rounded
        case "mono": .monospaced
        default: .default
        }
    }

    var body: some View {
        Text(verbatim: text)
            .font(.system(style, design: design, weight: .semibold)).multilineTextAlignment(.center)
            .foregroundStyle(color == "yellow" ? Color.yellow : color == "cyan" ? .cyan : .white)
            .shadow(color: .black, radius: 2, y: 1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.black.opacity(background == "none" ? 0 : background == "dim" ? 0.44 : 0.86),
                in: RoundedRectangle(cornerRadius: 5))
            .allowsHitTesting(false)
    }
}
