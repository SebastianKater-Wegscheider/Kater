// SPDX-License-Identifier: MPL-2.0
import AVKit
import MediaCore
import SwiftUI

// Keep the remote inside the current NavigationStack destination. A bottom
// inset outside the stack can take focus and make Back exit the app.
extension View {
    @ViewBuilder func musicInset() -> some View {
        #if os(tvOS)
            safeAreaInset(edge: .bottom, spacing: 0) { TVMusicInset() }
        #else
            self
        #endif
    }
}

#if os(tvOS)
private struct TVMusicInset: View {
    @Environment(Library.self) private var library
    var body: some View {
        if library.music.visible { MusicMini(music: library.music).focusSection() }
    }
}
#endif

struct MusicMini: View {
    let music: MusicPlayback
    var body: some View {
        if let track = music.current {
            let detail = music.issue != nil ? Text("Retry") : track.artist.map { Text(verbatim: $0) }
            HStack(spacing: 10) {
                Button { music.expanded = true } label: {
                    HStack(spacing: 12) {
                        MusicCover(artwork: track.artwork)
                            #if os(tvOS)
                                .frame(width: 68)
                            #else
                                .frame(width: 40)
                            #endif
                        ViewThatFits(in: .vertical) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: track.title).font(.headline)
                                if let detail { detail.font(.caption).foregroundStyle(.secondary) }
                            }.fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: track.title).font(.caption.bold())
                        }
                        .lineLimit(1)
                        #if os(iOS)
                            .frame(maxHeight: 44, alignment: .leading)
                        #endif
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: track.title))
                .accessibilityValue(detail ?? Text(verbatim: ""))
                .accessibilityIdentifier("music.mini")
                MusicToggle(music: music)
                Button { music.next() } label: {
                    Image(systemName: "forward.fill").frame(minWidth: 44, minHeight: 44)
                }.accessibilityLabel("Next Track")
                .disabled(music.queue.upcoming.isEmpty && music.queue.repeatMode != .all)
            }
            #if os(tvOS)
                .padding(.horizontal, 28).padding(.vertical, 16).background(.regularMaterial)
            #else
                .buttonStyle(.plain).padding(.leading, 8).padding(.trailing, 4)
            #endif
        }
    }
}

private struct MusicToggle: View {
    let music: MusicPlayback
    var body: some View {
        Button { music.perform(.toggle) } label: {
            if music.loading { ProgressView().frame(minWidth: 44, minHeight: 44) }
            else {
                Image(systemName: music.playing ? "pause.fill" : "play.fill")
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .accessibilityLabel(music.loading ? Text("Cancel") : music.playing ? Text("Pause") : Text("Play"))
        .accessibilityIdentifier("music.toggle")
    }
}

struct MusicPlayerView: View {
    let music: MusicPlayback
    #if os(tvOS)
        @FocusState private var primaryFocused: Bool
    #endif
    @State private var seeking: Double?
    @State private var queue = false
    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    @State private var tool: MusicToolSelection?
    #endif
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        NavigationStack {
            Group {
                if queue {
                    MusicUpcoming(music: music)
                        #if os(tvOS)
                            .background(Color.black.ignoresSafeArea())
                        #endif
                } else if let track = music.current {
                    ScrollView {
                        #if os(tvOS)
                            HStack(alignment: .center, spacing: 112) {
                                MusicCover(artwork: track.artwork)
                                    .frame(width: 550).shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                                VStack(spacing: 42) {
                                    songTitle(track)
                                    actions(track)
                                }.frame(width: 850)
                            }
                            .frame(maxWidth: .infinity, minHeight: 740)
                            .padding(.vertical, 30)
                        #else
                            VStack(spacing: 24) {
                                MusicCover(artwork: track.artwork)
                                    .frame(maxWidth: 350).padding(.horizontal, 22)
                                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                                songTitle(track)
                                actions(track)
                            }
                            .frame(maxWidth: 540)
                            .padding(.horizontal, 24).padding(.vertical, 22)
                            .frame(maxWidth: .infinity)
                        #endif
                    }
                    .background {
                        ZStack {
                            Color.black
                            if !solid && music.issue == nil {
                                MusicCover(artwork: track.artwork).scaledToFill().scaleEffect(1.3).blur(radius: 80)
                                LinearGradient(colors: [.black.opacity(0.4), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                            }
                        }.ignoresSafeArea().allowsHitTesting(false)
                    }
                }
            }
            .navigationTitle(queue ? Text("Playing Next") : Text("Now Playing"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if queue { Button("Done") { queue = false } }
                    else {
                        Button { music.expanded = false } label: {
                            Label("Minimize", systemImage: "chevron.down")
                        }.accessibilityIdentifier("music.collapse")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(.white)
        #if os(tvOS)
            .onPlayPauseCommand { music.perform(.toggle) }
            .onExitCommand { if queue { queue = false } else { music.expanded = false } }
        #elseif os(iOS)
            .presentationSizing(.page)
        #elseif os(macOS)
            .frame(minWidth: 430, idealWidth: 500, minHeight: 500, idealHeight: 740)
        #endif
    }

    private func songTitle(_ track: MediaCore.MusicTrack) -> some View {
        VStack(spacing: 6) {
            Text(verbatim: track.title).font(.title2.bold())
            if let artist = track.artist { Text(verbatim: artist).foregroundStyle(.white) }
        }.multilineTextAlignment(.center)
    }

    @ViewBuilder private func actions(_ track: MediaCore.MusicTrack) -> some View {
        if let issue = music.issue {
            MusicRecovery(issue: issue, scope: track.id.scope, player: true) { music.play() }
                #if os(tvOS)
                .frame(maxWidth: .infinity)
                .focusSection()
                #endif
        }
        if music.storageIssue { Text("Could not save your listening position.").font(.callout) }
        timeline
        transport
        HStack(spacing: 16) {
            #if os(iOS)
                MusicRoutes().frame(width: 44, height: 44).accessibilityLabel("Audio")
            #endif
            Button { queue = true } label: {
                Label("Playing Next", systemImage: "list.bullet")
                    #if os(tvOS)
                        .frame(maxWidth: .infinity)
                    #endif
            }
                .accessibilityIdentifier("music.queue")
            Button { music.toggleSaved(track) } label: {
                if music.saved.contains(where: { $0.id == track.id }) {
                    Label("Remove from Saved", systemImage: "bookmark.fill")
                } else { Label("Save for Later", systemImage: "bookmark") }
            }.labelStyle(.iconOnly)
            #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
            Button { tool = .init(track: track) } label: {
                Label("Song Options", systemImage: "ellipsis.circle")
            }
            .labelStyle(.iconOnly)
            .accessibilityIdentifier("music.options")
            .songOptions($tool, accounts: music.accounts)
            #endif
        }
        #if os(tvOS)
            .frame(maxWidth: .infinity)
            .focusSection()
        #endif
        Button("Stop", role: .destructive) { music.stop() }
            #if os(tvOS)
                .frame(maxWidth: .infinity)
                .focusSection()
            #endif
    }

    private var timeline: some View {
        VStack {
            #if os(tvOS)
                ProgressView(value: min(music.elapsed, music.duration), total: max(1, music.duration))
                HStack {
                    Button("−15") { music.seek(music.elapsed - 15) }
                    Button("+15") { music.seek(music.elapsed + 15) }
                }
            #else
                Slider(value: Binding(get: { min(seeking ?? music.elapsed, max(1, music.duration)) },
                                      set: { seeking = $0 }),
                       in: 0...max(1, music.duration), onEditingChanged: { editing in
                    if !editing, let seconds = seeking { music.seek(seconds); seeking = nil }
                }).accessibilityLabel("Playback position").disabled(music.duration <= 0)
            #endif
            HStack {
                Text(verbatim: musicTime(seeking ?? music.elapsed))
                Spacer()
                Text(verbatim: "−" + musicTime(music.duration - (seeking ?? music.elapsed)))
            }.monospacedDigit().font(.caption.weight(.medium)).foregroundStyle(.white)
        }.onChange(of: music.queue.current?.id) { seeking = nil }
    }

    private var transport: some View {
        HStack(spacing: 18) {
            Button { music.edit { $0.toggleShuffle() } } label: {
                Label("Shuffle", systemImage: "shuffle").opacity(music.queue.shuffled ? 1 : 0.55)
            }
            Button { music.previous() } label: { Label("Previous Track", systemImage: "backward.fill") }
            MusicToggle(music: music).font(.largeTitle)
                #if os(tvOS)
                    .focused($primaryFocused)
                    .defaultFocus($primaryFocused, true)
                    .onAppear { primaryFocused = true }
                #endif
            Button { music.next() } label: { Label("Next Track", systemImage: "forward.fill") }
                .disabled(music.queue.upcoming.isEmpty && music.queue.repeatMode != .all)
            Button {
                music.edit { queue in
                    switch queue.repeatMode {
                    case .off: queue.repeatMode = .all
                    case .all: queue.repeatMode = .one
                    case .one: queue.repeatMode = .off
                    }
                }
            } label: {
                Label("Repeat", systemImage: music.queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .opacity(music.queue.repeatMode == .off ? 0.55 : 1)
            }
        }.font(.title2).labelStyle(.iconOnly)
        #if os(tvOS)
            .frame(maxWidth: .infinity)
            .focusSection()
        #else
            .buttonStyle(.plain)
        #endif
    }
}

private struct MusicUpcoming: View {
    let music: MusicPlayback
    var body: some View {
        List {
            if let current = music.current {
                Section("Now Playing") { Text(verbatim: current.title) }
            }
            Section("Playing Next") {
                let next = Array(music.queue.upcoming)
                ForEach(Array(next.enumerated()), id: \.element.id) { index, entry in
                    HStack {
                        Button { music.jump(entry.id) } label: {
                            Text(verbatim: entry.track.title).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Menu {
                            if index > 0 {
                                Button("Move Up") { music.edit { $0.move(entry.id, to: index - 1) } }
                            }
                            if index + 1 < next.count {
                                Button("Move Down") { music.edit { $0.move(entry.id, to: index + 1) } }
                            }
                            Button("Remove", role: .destructive) { music.edit { $0.remove(entry.id) } }
                        } label: { Label("More", systemImage: "ellipsis").labelStyle(.iconOnly) }
                    }
                }
                #if !os(tvOS)
                    .onMove { offsets, target in
                        guard let from = offsets.first, offsets.count == 1 else { return }
                        music.edit { $0.move(next[from].id, to: target > from ? target - 1 : target) }
                    }
                #endif
            }
        }
        #if os(iOS)
            .environment(\.editMode, .constant(.active))
        #endif
    }
}

#if os(iOS)
private struct MusicRoutes: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
