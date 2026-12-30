// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchContinueBooks: View {
    @EnvironmentObject private var audio: Listening
    var body: some View {
        if audio.enabled {
            let recent = audio.books.filter { ($0.progress?.resume ?? 0) > 0 }
                .sorted { ($0.progress?.updated ?? .distantPast) > ($1.progress?.updated ?? .distantPast) }
            if !recent.isEmpty {
                Section("Continue Listening") {
                    ForEach(recent.prefix(3)) { TouchBookLink(book: $0) }
                }
            }
        }
    }
}

struct TouchBooks: View {
    @EnvironmentObject private var audio: Listening
    @State private var query = ""

    var body: some View {
        List {
            if !audio.enabled { NavigationLink("Add source") { TouchSetup() } }
            if let issue = audio.catalogueIssue {
                Text(verbatim: touchMessage(issue))
                Button("Retry") { Task { await audio.refresh(force: true) } }
            }
            if audio.refreshing { ProgressView() }
            let series = audio.shelf.series.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
            let books = query.isEmpty ? audio.shelf.singles : audio.books.filter { book in
                book.matches(query) && !series.contains(where: { $0.id == book.series?.id })
            }
            if books.isEmpty && series.isEmpty && !audio.refreshing { Text("No results") }
            ForEach(series) { TouchSeriesLink(series: $0) }
            ForEach(books) { TouchBookLink(book: $0) }
        }
        .navigationTitle("Audiobooks")
        .background(TouchBackTitle())
        .searchable(text: $query)
        .refreshable { await audio.refresh(force: true) }
    }
}

struct TouchSeriesLink: View {
    @EnvironmentObject private var audio: Listening
    let series: AudiobookSeries

    var body: some View {
        NavigationLink {
            let current = audio.shelf.series.first { $0.id == series.id } ?? series
            List {
                if let book = current.inProgress {
                    Section("Continue Listening") { TouchBookLink(book: book) }
                }
                Section("Episodes") {
                    ForEach(current.episodes) { TouchBookLink(book: $0) }
                }
            }.navigationTitle(current.name)
                .background(TouchBackTitle())
        } label: {
            TouchRow(title: series.name, detail: series.inProgress?.title ?? series.lastPlayed?.title ?? "")
        }
    }
}

struct TouchBookLink: View {
    let book: Audiobook
    var downloadID: UUID?

    var body: some View {
        NavigationLink {
            TouchBookDetail(book: book, downloadID: downloadID)
        } label: {
            HStack(spacing: 12) {
                TouchCover(book: book)
                TouchRow(title: book.title, detail: book.author ?? "",
                         progress: book.duration > 0 ? book.progress.map { $0.seconds / book.duration } : nil)
            }
        }
    }
}

private struct TouchCover: View {
    @EnvironmentObject private var audio: Listening
    let book: Audiobook
    @State private var cover: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.1)
            if let cover { Image(uiImage: cover).resizable().scaledToFit() }
            else { Image(systemName: "headphones") }
        }
        .frame(width: 56, height: 56).cornerRadius(7).accessibilityHidden(true)
        .task(id: book.recording) {
            cover = nil
            let image = await audio.cover(book)
            if !Task.isCancelled { cover = image }
        }
    }
}

private struct TouchBookDetail: View {
    @EnvironmentObject private var audio: Listening
    @Environment(\.dismiss) private var dismiss
    let book: Audiobook
    var downloadID: UUID?

    var body: some View {
        if let downloadID {
            let copy = audio.downloads[book.id]
            Group {
                if let copy, copy.id == downloadID, audio.catalogueIssue != .rejected,
                   audio.books.contains(where: { $0.id == book.id }) {
                    TouchRecording(book: audio.savedBook(copy), saved: true)
                } else {
                    Text("Unavailable on this device")
                }
            }
            .onChange(of: copy?.id) { if $0 != downloadID { dismiss() } }
        } else if let current = audio.books.first(where: { $0.id == book.id }) {
            TouchRecording(book: current, saved: false).id(current.recording)
        } else {
            Text("Unavailable on this device")
        }
    }
}

private struct TouchRecording: View {
    @EnvironmentObject private var audio: Listening
    let book: Audiobook
    let saved: Bool
    @State private var chapters: [ListeningSession.Chapter]?
    @State private var chapterIssue: String?

    var body: some View {
        let separate = saved && !audio.listed(book)
        let playable = !separate || audio.copy(for: book)?.finished == true
        List {
            Section {
                HStack {
                    TouchCover(book: book)
                    TouchRow(title: book.title, detail: book.author ?? "")
                }
                if playable {
                    Button { audio.start(book) } label: {
                        Label((book.progress?.resume ?? 0) > 0 ? "Resume" : "Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .modifier(TouchPlaybackLabel())
                    }.buttonStyle(.borderedProminent)
                }
                TouchBookDownload(book: book).id(audio.downloads[book.id]?.id)
            }
            Section("Chapters") {
                if !playable { Text("This download is incomplete.") }
                else if let chapters {
                    ForEach(chapters) { chapter in
                        Button { audio.start(book, at: chapter) } label: {
                            TouchRow(title: chapter.title ?? touchTime(chapter.start), detail: touchTime(chapter.start))
                        }
                    }
                } else if let chapterIssue { Text(verbatim: chapterIssue) }
                else { ProgressView() }
            }
        }
        .navigationTitle(separate ? "Saved Edition" : "Audiobooks")
        .task(id: book.recording) {
            guard playable else { return }
            do { chapters = try await audio.chapters(for: book) }
            catch { chapterIssue = touchMessage(error) }
        }
    }
}

private struct TouchBookDownload: View {
    @EnvironmentObject private var audio: Listening
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var type
    let book: Audiobook
    @State private var plan: BookDownload?
    @State private var unavailable = false
    @State private var confirming = false
    @State private var removing = false

    private func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
            .replacingOccurrences(of: " ", with: "\u{00a0}")
    }

    var body: some View {
        let copy = audio.downloads[book.id]
        let active = audio.transfers[book.id] != nil
        if let copy, !copy.matches(book) {
            NavigationLink("View Saved Edition") {
                TouchBookDetail(book: audio.savedBook(copy), downloadID: copy.id)
            }
            Text("To download this edition, first remove the saved one.")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if let copy {
            if audio.catalogueIssue == .rejected {
                Text("Unavailable on this device")
            } else if copy.finished {
                let separator = type.isAccessibilitySize ? "\n" : " · "
                Label {
                    Text(verbatim: locale.label("Available Offline") + separator + size(copy.bytes))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "checkmark.circle.fill") }
                .accessibilityIdentifier("book.available")
            } else {
                let received = audio.downloadedBytes[book.id] ?? 0
                VStack(alignment: .leading, spacing: 6) {
                    Text(active ? (received >= copy.bytes ? "Verifying…" : "Downloading") : "Paused")
                    ProgressView(value: Double(received), total: Double(max(copy.bytes, 1)))
                        .accessibilityLabel("Download progress")
                    Text("\(size(received)) of \(size(copy.bytes))").monospacedDigit()
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if active {
                    Button("Pause Download") { audio.pauseDownload(book.id) }
                } else if audio.listed(book) {
                    Button("Resume Download") { audio.download(copy) }
                }
            }
            Button("Remove Download", role: .destructive) { removing = true }
                .disabled(audio.current?.recording.matches(book.recording) == true)
                .confirmationDialog("Remove this download from the device?", isPresented: $removing,
                                    titleVisibility: .visible) {
                    Button("Remove Download", role: .destructive) { Task { await audio.removeDownload(copy) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if audio.listed(copy.savedBook) {
                        Text("The audiobook stays on the server. Your listening position is kept.")
                    } else {
                        Text("You may not be able to download this edition again. Your listening position is kept.")
                    }
                }
        } else if active {
            ProgressView("Preparing download…")
        } else if let plan {
            Button { confirming = true } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Download Audiobook")
                        Text(verbatim: size(plan.bytes)).font(.subheadline).monospacedDigit()
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "arrow.down.circle") }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: locale.label("Download Audiobook") + " · " + size(plan.bytes)))
            .accessibilityIdentifier("book.download")
            .confirmationDialog("Download Audiobook", isPresented: $confirming, titleVisibility: .visible) {
                Button("Download Audiobook") { audio.download(plan) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: book.title + " · " + size(plan.bytes) + "\n"
                    + locale.label("Keep Kater open while all audio files and chapters are saved."))
            }
        } else if unavailable {
            Text("This audiobook can’t be downloaded right now.").foregroundStyle(.secondary)
            Button("Try Again") { unavailable = false }
        } else {
            ProgressView("Checking download size…")
                .task(id: book.id) {
                    do {
                        let result = try await audio.downloadInfo(book)
                        if !Task.isCancelled { plan = result }
                    } catch { if !Task.isCancelled { unavailable = true } }
                }
        }
        if let message = audio.downloadIssues[book.id], copy?.matches(book) != false { Text(verbatim: locale.label(message)) }
    }
}

struct TouchMiniPlayer: View {
    @EnvironmentObject private var audio: Listening

    var body: some View {
        if let book = audio.current {
            HStack(spacing: 4) {
                Button { audio.expanded = true } label: {
                    Text(verbatim: book.title).lineLimit(2).font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                }
                if audio.issue == nil && audio.conflict == nil && !audio.loading {
                    TouchIcon(name: audio.playing ? "pause.fill" : "play.fill",
                              label: audio.playing ? "Pause" : "Play") { audio.toggle() }
                        .accessibilityIdentifier("touch.mini.toggle")
                }
                TouchIcon(name: "xmark", label: "Stop") { audio.stop() }
            }.padding(.horizontal, 12).background(.regularMaterial)
        }
    }
}

struct TouchBookPlayer: View {
    @EnvironmentObject private var audio: Listening
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NavigationView {
            if let book = audio.current {
                List {
                    Section {
                        HStack(spacing: 10) {
                            if !size.isAccessibilitySize { TouchCover(book: book) }
                            TouchRow(title: book.title, detail: book.author ?? "")
                        }
                        if let issue = audio.issue {
                            Text(verbatim: touchMessage(issue))
                            Button("Retry") { audio.retry() }
                        } else if let conflict = audio.conflict {
                            Text("Where would you like to continue?")
                            Button { audio.begin(at: conflict.position.resume) } label: {
                                Text("On This Device") + Text(verbatim: " · " + touchTime(conflict.position.resume))
                            }
                            if let remote = audio.session?.progress {
                                Button { audio.begin(at: remote.resume) } label: {
                                    Text("On the Server") + Text(verbatim: " · " + touchTime(remote.resume))
                                }
                            }
                        } else if audio.loading { ProgressView() }
                        else { transport }
                    }
                    if let session = audio.session, audio.issue == nil && audio.conflict == nil {
                        NavigationLink("Chapters") {
                            List(session.chapters) { chapter in
                                Button { audio.seek(chapter.start) } label: {
                                    TouchRow(title: chapter.title ?? touchTime(chapter.start),
                                             detail: touchTime(chapter.start))
                                }.accessibilityAddTraits(audio.chapter == chapter ? .isSelected : [])
                            }.navigationTitle("Chapters")
                        }
                        TouchRate(speed: audio.speed, change: { audio.changeSpeed($0) })
                        Section("Sleep Timer") {
                            if let end = audio.timerEnd { Text(end, style: .timer) }
                            if audio.timerEnd != nil || audio.chapterEnd != nil {
                                Button("Cancel Timer") { audio.cancelTimer() }
                            }
                            if audio.chapter != nil {
                                Button("End of Chapter") { audio.sleepAtChapterEnd() }
                            }
                            ForEach([15, 30, 60], id: \.self) { time in
                                Button("\(time) min") { audio.sleepAfter(time) }
                            }
                        }
                    }
                    if let next = audio.nextEpisode {
                        Button { audio.start(next) } label: {
                            TouchRow(title: Languages.current.label("Next Episode"), detail: next.title)
                        }
                    }
                }
                .listStyle(.plain)
                .navigationBarTitleDisplayMode(.inline)
                .background(TouchBackTitle())
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Minimise") { audio.expanded = false }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Stop") { audio.stop() }
                    }
                }
            }
        }.navigationViewStyle(.stack)
    }

    private var transport: some View {
        VStack(spacing: 6) {
            if let title = audio.chapter?.title { Text(verbatim: title).font(.subheadline) }
            TouchTimeline(position: audio.position, duration: audio.duration, seek: audio.seek)
            HStack {
                TouchIcon(name: "gobackward.15", label: "Back 15 Seconds") { audio.seek(audio.position - 15) }
                Spacer()
                TouchIcon(name: audio.playing ? "pause.fill" : "play.fill",
                          label: audio.playing ? "Pause" : "Play") { audio.toggle() }
                    .foregroundColor(.white).background(Color.accentColor).clipShape(Circle())
                    .accessibilityIdentifier("touch.listening.toggle")
                Spacer()
                TouchIcon(name: "goforward.30", label: "Forward 30 Seconds") { audio.seek(audio.position + 30) }
            }.buttonStyle(.borderless)
        }
    }
}
