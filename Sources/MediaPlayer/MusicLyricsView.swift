// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import MediaCore
import SwiftUI

/// Own the reading position in Now Playing, so showing Playing Next does
/// not discard a paragraph or cause a second request.
@MainActor @Observable
final class SongText {
    struct Request: Identifiable {
        let id: UUID
        let entry: MusicQueue.Entry
        let client: OpenSubsonic

        @MainActor init?(_ music: MusicPlayback) {
            guard let entry = music.queue.current,
                  let client = music.accounts.client(for: entry.track.id.scope.id),
                  client.scope == entry.track.id.scope else { return nil }
            #if !os(tvOS)
            guard entry.track.localCopy == nil else { return nil }
            #endif
            self.entry = entry
            self.client = client
            id = music.generation
        }
    }

    enum Content { case loading, available(MusicLyrics), empty, failed }
    var pending: Request?
    var following = true
    var anchor: Int?
    private(set) var content: Content = .loading
    private var approval: MusicLyrics.Approval?
    private var generation: UUID?
    @ObservationIgnored private var work: Task<Void, Never>?

    func visible(in music: MusicPlayback) -> Bool {
        guard generation == music.generation, let approval, let entry = music.queue.current else { return false }
        return approval.matches(entry, on: music.accounts.client(for: entry.track.id.scope.id))
    }

    func confirm(_ request: Request, in music: MusicPlayback) {
        guard request.id == music.generation else { return }
        close()
        approval = .init(confirmingOwnTextFor: request.entry, on: request.client)
        generation = request.id
        load(in: music)
    }

    func load(in music: MusicPlayback) {
        guard visible(in: music), let request = Request(music), let approval else { close(); return }
        work?.cancel()
        content = .loading
        work = Task { [weak self, weak music] in
            let result: Content
            do {
                let text = try await request.client.lyrics(for: request.entry, approval: approval)
                result = text.map(Content.available) ?? .empty
            } catch MusicLibraryError.missing {
                result = .empty
            } catch {
                result = .failed
            }
            guard !Task.isCancelled, let self, let music, visible(in: music), self.approval?.id == approval.id else { return }
            content = result
        }
    }

    func close() {
        work?.cancel()
        work = nil
        content = .loading
        pending = nil
        approval = nil
        generation = nil
        following = true
        anchor = nil
    }
}

struct LyricsButton: View {
    let music: MusicPlayback
    let text: SongText

    var body: some View {
        if text.visible(in: music) {
            Button("Close") { text.close() }
                .accessibilityIdentifier("music.lyricsClose")
        } else if let request = SongText.Request(music) {
            Button("Lyrics", systemImage: "quote.bubble") { text.pending = request }
                .accessibilityIdentifier("music.lyrics")
                .alert("Show lyrics for this recording?", isPresented: Binding(
                    get: { text.pending != nil }, set: { if !$0 { text.pending = nil } }
                ), presenting: text.pending) { pending in
                    Button("Show Lyrics") { text.confirm(pending, in: music) }
                        .accessibilityIdentifier("music.lyricsConfirm")
                    Button("Cancel", role: .cancel) {}
                } message: { pending in
                    Text("\(pending.entry.track.title)\n\nOnly continue for your own lyrics if your library serves them directly without external services and you can display and sync them here. Kater won’t save them.")
                }
        }
    }
}

struct MusicLyricsView: View {
    let music: MusicPlayback
    @Bindable var text: SongText
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    #if os(tvOS)
    @FocusState private var focused: Int?
    #endif

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay {
            switch text.content {
            case .loading:
                VStack(spacing: 16) {
                    ProgressView()
                    Button("Cancel") { text.close() }
                }
            case .empty:
                Text("No lyrics for this recording.")
            case .failed:
                VStack(spacing: 16) {
                    Text("Couldn’t load lyrics.")
                    Button("Retry") { text.load(in: music) }
                }
            case .available(let lyrics):
                reader(lyrics)
            }
        }
    }

    private func reader(_ lyrics: MusicLyrics) -> some View {
        let current = lyrics.current(at: music.elapsed)
        return VStack(spacing: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(lyrics.lines) { line in
                        row(line, selected: line.id == current)
                            .id(line.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $text.anchor, anchor: .center)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { text.following = false }
            }
            .onChange(of: current, initial: true) {
                guard let current, text.following, !voiceOver else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { text.anchor = current }
            }
            #if os(tvOS)
            .onChange(of: focused) { if focused != nil { text.following = false } }
            #endif
            if lyrics.synchronized && (!text.following || voiceOver) {
                Button("Follow Along") {
                    text.following = true
                    text.anchor = current ?? lyrics.lines.first?.id
                }
                .accessibilityIdentifier("music.lyricsFollow")
            }
        }
    }

    @ViewBuilder private func row(_ line: MusicLyrics.Line, selected: Bool) -> some View {
        let label = Text(verbatim: line.text)
            .font(.title2.weight(.semibold))
            .foregroundStyle(selected ? .white : Color(white: 0.8))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let position = line.seekTime(duration: music.duration) {
            Button {
                music.seek(position)
                text.following = true
                text.anchor = line.id
            } label: { label.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(Text(verbatim: musicTime(position)))
            .accessibilityIdentifier("music.lyric.\(line.id)")
            #if os(tvOS)
            .focused($focused, equals: line.id)
            #endif
        } else {
            label
                #if os(tvOS)
                .focusable()
                .focused($focused, equals: line.id)
                #endif
        }
    }
}
#endif
