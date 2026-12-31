// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

private extension View {
    @ViewBuilder func listeningTitleStyle() -> some View {
        #if os(iOS)
            navigationBarTitleDisplayMode(.inline)
        #else
            self
        #endif
    }

    @ViewBuilder func listeningRowStyle() -> some View {
        #if os(tvOS)
            buttonStyle(TVRowStyle(inset: 24))
        #else
            buttonStyle(.plain)
        #endif
    }
}

private func timecode(_ seconds: Double) -> String {
    let time = max(0, Int(seconds))
    if time >= 3600 { return String(format: "%d:%02d:%02d", time / 3600, time / 60 % 60, time % 60) }
    return String(format: "%d:%02d", time / 60, time % 60)
}

struct BookCover: View {
    let audio: Listening
    let book: Audiobook
    let size: CGFloat
    var preview: (any AudiobookProvider)?
    @State private var artwork: BookImage?

    private struct Request: Equatable {
        let connection: UUID?
        let recording: Audiobook.Recording
        let hasCover: Bool
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.secondary.opacity(0.14))
            if let artwork {
                #if os(macOS)
                    Image(nsImage: artwork).resizable().scaledToFit()
                #else
                    Image(uiImage: artwork).resizable().scaledToFit()
                #endif
            } else {
                Image(systemName: "headphones").font(.system(size: max(1, size * 0.37))).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: Request(connection: audio.connection?.connection, recording: book.recording, hasCover: book.hasCover)) {
            artwork = nil
            guard book.hasCover else { return }
            let image: BookImage?
            if let preview {
                image = try? await BookImage(data: preview.cover(book))
            } else {
                image = await audio.cover(book)
            }
            if !Task.isCancelled { artwork = image }
        }
    }
}

private struct BookInfo: View {
    let book: Audiobook
    var prominent = false
    @Environment(\.locale) private var locale

    var largeCover: Listening? = nil

    @ViewBuilder private var name: some View {
        if prominent, let series = book.series {
            if let number = series.sequence {
                Text("\(series.name) · \(Text("Episode \(number)"))").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(verbatim: series.name).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        Text(verbatim: prominent ? book.episodeTitle : book.title).font(prominent ? .title2.bold() : .headline)
        if (!prominent || book.series == nil), let author = book.author, !author.isEmpty {
            Text(verbatim: author).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func time(_ start: Double) -> some View {
        let remaining = Duration.seconds(book.duration - start).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .up)).locale(locale))
        return Group {
            if book.progress?.finished == true { Label("Finished", systemImage: "checkmark") }
            else if start > 0 { Text("\(remaining) left") }
            else { Text(verbatim: remaining) }
        }.font(.subheadline).foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: largeCover == nil ? 5 : 12) {
            let start = min(book.progress?.resume ?? 0, book.duration)
            if let largeCover {
                HStack(spacing: 14) {
                    BookCover(audio: largeCover, book: book, size: 78)
                    VStack(alignment: .leading, spacing: 5) { name }
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    time(start)
                    Spacer(minLength: 0)
                    Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            } else {
                name
                time(start)
            }
            if start > 0 {
                ProgressView(value: start, total: book.duration)
                    #if os(tvOS)
                        .tint(.primary).background(.primary.opacity(0.18), in: Capsule())
                        .padding(.top, prominent ? 12 : 4)
                    #endif
                    .accessibilityLabel("Listening progress")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct ListenButton: View {
    let audio: Listening
    let book: Audiobook
    @Environment(Playback.self) private var playback
    var compact = false

    var body: some View {
        let title: LocalizedStringKey = (book.progress?.resume ?? 0) > 0 ? "Continue Listening" : "Listen"
        Button {
            audio.start(book)
        } label: {
            Label(title, systemImage: "play.fill")
                .font(.headline).frame(maxWidth: compact ? nil : .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .disabled(playback.choice != nil)
        .accessibilityIdentifier("listening.play")
    }
}

#if !os(tvOS)
    struct SavedBookDetail: View {
        let audio: Listening
        let id: UUID
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            let copy = audio.downloads.values.first { $0.id == id }
            Group {
                if let copy, audio.enabled, audio.catalogueIssue != .rejected,
                   audio.books.contains(where: { $0.id == copy.book.id }) {
                    BookDetail(audio: audio, book: audio.savedBook(copy), saved: true)
                } else {
                    ContentUnavailableView("Title unavailable", systemImage: "headphones")
                }
            }
            .onChange(of: copy?.id) { _, value in
                if value == nil { dismiss() }
            }
        }
    }
#endif

struct BookDetail: View {
    let audio: Listening
    let book: Audiobook
    var saved = false

    var body: some View {
        let recording = saved ? book : audio.books.first { $0.id == book.id } ?? book
        let separate = saved && !audio.listed(recording)
        let playable = !separate || audio.copy(for: recording)?.finished == true
        ScrollView {
            VStack(spacing: 22) {
                #if os(tvOS)
                    Text("Audiobook").font(.headline).accessibilityAddTraits(.isHeader)
                #endif
                BookCover(audio: audio, book: recording, size: 212)
                BookInfo(book: recording, prominent: true)
                if let narrator = recording.narrator, !narrator.isEmpty {
                    Text("Narrated by \(narrator)").frame(maxWidth: .infinity, alignment: .leading)
                }
                if playable { ListenButton(audio: audio, book: recording) }
                #if !KATER_IOS15
                    if !saved { SaveForLaterButton(book: recording) }
                #endif
                #if !os(tvOS)
                    BookDownloadControls(audio: audio, book: recording)
                        .id(recording.recording).id(audio.connection?.connection)
                #endif
                if playable {
                    BookChapters(audio: audio, book: recording)
                        .id(recording.recording).id(audio.connection?.connection)
                }
            }.padding(24)
        }
        #if !os(tvOS)
            .navigationTitle(separate ? "Saved Edition" : "Audiobook").listeningTitleStyle()
        #endif
    }
}

private struct BookChapters: View {
    let audio: Listening
    let book: Audiobook
    @Environment(Playback.self) private var playback
    @Environment(\.dynamicTypeSize) private var type
    @State private var chapters: [ListeningSession.Chapter]?
    @State private var failed = false
    @State private var retry = 0

    private var playingChapters: [ListeningSession.Chapter] {
        guard audio.current?.recording.matches(book.recording) == true else { return [] }
        return audio.session?.chapters ?? []
    }

    private var position: Double? {
        if audio.current?.recording.matches(book.recording) == true, audio.session != nil, audio.conflict == nil {
            return audio.position
        }
        guard let progress = book.progress, !progress.finished else { return nil }
        return progress.seconds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if chapters?.isEmpty != true {
                Text("Chapters").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 12)
            }
            if let chapters {
                ForEach(chapters.indexedRows, id: \.element.id) { index, chapter in
                    VStack(spacing: 0) {
                        row(chapter, number: index + 1)
                        if index < chapters.count - 1 { Divider().padding(.leading, 36) }
                    }
                }
            } else if failed {
                Text("Chapters unavailable").foregroundStyle(.secondary).padding(.bottom, 8)
                Button("Try Again") { retry += 1 }.buttonStyle(.bordered)
            } else {
                ProgressView("Loading chapters…").frame(maxWidth: .infinity)
            }
        }
        .task(id: retry) {
            guard chapters == nil, playingChapters.isEmpty else { return }
            failed = false
            do {
                let result = try await audio.chapters(for: book)
                guard !Task.isCancelled, chapters == nil else { return }
                chapters = result
            } catch {
                if !Task.isCancelled, chapters == nil { failed = true }
            }
        }
        .onChange(of: playingChapters, initial: true) { _, live in
            // Embedded chapters can arrive after the player has opened the file.
            if !live.isEmpty { chapters = live }
        }
    }

    private func row(_ chapter: ListeningSession.Chapter, number: Int) -> some View {
        let selected = position.map { chapter.start <= $0 && $0 < chapter.end } ?? false
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            audio.start(book, at: chapter)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "waveform" : "play.fill")
                    .font(selected ? .body : .caption)
                    #if !os(tvOS)
                        .foregroundStyle(selected ? Color.blue : Color.secondary)
                    #endif
                    .frame(width: 24).accessibilityHidden(true)
                layout {
                    chapterTitle(chapter, number: number, numbered: false)
                        .fontWeight(selected ? .semibold : .regular)
                        #if !os(tvOS)
                            .foregroundStyle(selected ? Color.blue : Color.primary)
                        #endif
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: timecode(chapter.start)).monospacedDigit()
                        .foregroundStyle(.secondary).fixedSize()
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 14).contentShape(Rectangle())
        }
        #if os(tvOS)
            .buttonStyle(TVRowStyle(inset: 24, background: .clear))
        #else
            .buttonStyle(.plain)
        #endif
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Listen")
        .accessibilityIdentifier("listening.chapter.\(number)")
        .disabled(playback.choice != nil)
    }
}

struct BookRows: View {
    let audio: Listening
    let books: [Audiobook]
    var directEpisodes = false

    var body: some View {
        #if os(tvOS)
            let gap: CGFloat = 24
        #else
            let gap: CGFloat = 0
        #endif
        LazyVStack(spacing: gap) {
            ForEach(books) { book in
                if directEpisodes, book.series != nil {
                    EpisodeButton(audio: audio, book: book, showSeries: true)
                } else {
                    NavigationLink {
                        BookDetail(audio: audio, book: book)
                    } label: {
                        HStack(spacing: 14) {
                            BookCover(audio: audio, book: book, size: 70)
                            BookInfo(book: book)
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }.padding(.vertical, 10).contentShape(Rectangle())
                    }.listeningRowStyle()
                }
                #if !os(tvOS)
                    if book.id != books.last?.id { Divider().padding(.leading, 84) }
                #endif
            }
        }
    }
}

private func episodeCount(_ count: Int) -> Text {
    count == 1 ? Text("1 episode") : Text("\(count) episodes")
}

private struct BookHeading: View {
    let title: Text
    let option: LocalizedStringKey
    @Binding var enabled: Bool
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var width
    #endif

    var body: some View {
        HStack {
            #if os(tvOS)
                title.font(.title3.bold()).accessibilityAddTraits(.isHeader)
            #else
                title.font(.title2.bold()).accessibilityAddTraits(.isHeader)
            #endif
            Spacer()
            #if os(tvOS)
                Button { enabled.toggle() } label: {
                    if enabled { Label(option, systemImage: "checkmark") }
                    else { Text(option) }
                }
                .font(.callout).accessibilityAddTraits(enabled ? .isSelected : [])
            #elseif os(iOS)
                if width == .compact || type.isAccessibilitySize {
                    Menu {
                        Toggle(option, isOn: $enabled)
                    } label: {
                        Label("Audiobook Options", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly).font(.title2).frame(minWidth: 44, minHeight: 44)
                    }
                } else {
                    Toggle(option, isOn: $enabled).toggleStyle(.switch).fixedSize(horizontal: false, vertical: true)
                }
            #else
                Toggle(option, isOn: $enabled).toggleStyle(.switch)
            #endif
        }
    }
}

struct BookGrid: View {
    let audio: Listening
    let series: [AudiobookSeries]
    let singles: [Audiobook]
    var shelfInset: CGFloat? = nil
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        #if os(tvOS)
            let columns = Array(repeating: GridItem(.flexible(), spacing: TVLayout.gap, alignment: .top), count: 5)
            let gap: CGFloat = 48
        #else
            let columns = [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 260 : 138), spacing: 18, alignment: .top)]
            let gap: CGFloat = 24
        #endif
        #if os(iOS) && !KATER_IOS15
            if let shelfInset {
                CatalogueRail(inset: shelfInset, spacing: 16, fitCaptions: series.count + singles.count <= 24) {
                    items
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: gap) { items }
            }
        #else
            LazyVGrid(columns: columns, alignment: .leading, spacing: gap) { items }
        #endif
    }

    @ViewBuilder private var items: some View {
        ForEach(series) { group in
            if let book = group.episodes.first(where: \.hasCover) ?? group.episodes.first {
                tile(book, title: group.name, detail: summary(group)) {
                    BookEpisodes(audio: audio, id: group.id)
                }
            }
        }
        ForEach(singles) { book in
            tile(book, title: book.title, detail: book.author.map { Text(verbatim: $0) }) {
                BookDetail(audio: audio, book: book)
            }
        }
    }

    private func summary(_ group: AudiobookSeries) -> Text {
        let count = episodeCount(group.episodes.count)
        if let number = group.inProgress?.series?.sequence {
            return Text("\(count) · \(Text("Episode \(number)"))")
        }
        return count
    }

    private func tile<Destination: View>(_ book: Audiobook, title: String, detail: Text?,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        let art = Color.clear.aspectRatio(1, contentMode: .fit).overlay {
            GeometryReader { area in
                BookCover(audio: audio, book: book, size: area.size.width)
            }
        }
        let caption = VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.headline).lineLimit(shelfInset == nil ? nil : 1)
            detail?.font(.subheadline).foregroundStyle(.secondary).lineLimit(shelfInset == nil ? nil : 1)
        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
            return VStack(alignment: .leading, spacing: 28) {
                NavigationLink(destination: destination, label: { art })
                    .buttonStyle(.card)
                    .buttonBorderShape(.roundedRectangle(radius: TVLayout.corner))
                    .accessibilityLabel(Text(verbatim: title))
                    .accessibilityValue(detail ?? Text(verbatim: ""))
                caption.accessibilityHidden(true)
            }
        #else
            let button = NavigationLink(destination: destination) {
                VStack(alignment: .leading, spacing: 10) { art; caption }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            #if os(iOS) && !KATER_IOS15
                return Group {
                    if shelfInset != nil { button.shelfTile(preferred: 150, spacing: 16) }
                    else { button }
                }
            #else
                return button
            #endif
        #endif
    }
}

private struct EpisodeButton: View {
    let audio: Listening
    let book: Audiobook
    var showSeries = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.locale) private var locale
    @Environment(Playback.self) private var playback

    var body: some View {
        #if os(tvOS)
            let size: CGFloat = 96
            let spacing: CGFloat = 22
        #else
            let size: CGFloat = 56
            let spacing: CGFloat = 14
        #endif
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: spacing))
        Button {
            audio.start(book)
        } label: {
            HStack(spacing: 8) {
                layout {
                    BookCover(audio: audio, book: book, size: size)
                    details
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").accessibilityHidden(true)
            }
            .padding(.vertical, 12).multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        #if os(tvOS)
            .buttonStyle(TVRowStyle(inset: 24, background: .clear))
        #else
            .buttonStyle(.plain)
        #endif
        .accessibilityHint("Listen")
        .disabled(playback.choice != nil)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showSeries, let name = book.series?.name {
                Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary)
            }
            let duration = Duration.seconds(book.duration).formatted(
                .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .up)).locale(locale))
            HStack {
                if let number = book.series?.sequence {
                    Text("\(Text("Episode \(number)")) · \(duration)")
                } else { Text(verbatim: duration) }
                if book.progress?.finished == true {
                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("Finished")
                }
            }.font(.subheadline).foregroundStyle(.secondary)
            Text(verbatim: book.episodeTitle).font(.headline)
            if let position = book.progress?.resume, position > 0 {
                ProgressView(value: min(position, book.duration), total: book.duration)
                    .accessibilityLabel("Listening progress").frame(maxWidth: 520)
                    #if os(tvOS)
                        .tint(.primary)
                    #endif
            }
        }
    }
}

struct BookEpisodes: View {
    let audio: Listening
    let id: AudiobookSeries.ID
    @AppStorage(Listening.advanceKey) private var advance = false

    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    private func missingVolume(_ group: AudiobookSeries) -> Bool {
        let numbers = Set(group.episodes.compactMap { $0.series?.sequence.flatMap(Int.init) }.filter { $0 > 0 })
        return (numbers.max() ?? 0) > numbers.count
    }
    #endif

    var body: some View {
        let group = audio.shelf.series.first { $0.id == id }
        ScrollView {
            if let group {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let book = group.inProgress ?? group.lastPlayed {
                        Text(book.progress?.finished == true ? "Last Played" : "Continue Listening")
                            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            #if os(tvOS)
                                .padding(.bottom, 22)
                            #endif
                        EpisodeButton(audio: audio, book: book).padding(.bottom, 24)
                    }
                    BookHeading(title: episodeCount(group.episodes.count), option: "Continue Automatically", enabled: $advance)
                        .padding(.bottom, 12)
                    ForEach(group.episodes) { book in
                        VStack(spacing: 0) {
                            EpisodeButton(audio: audio, book: book)
                            Divider()
                        }
                    }
                    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                    if missingVolume(group) {
                        RequestLinks(search: group.name, booksOnly: true).padding(.top, 16)
                    }
                    #endif
                }
                #if os(tvOS)
                    .padding(.horizontal, TVLayout.margin).padding(.vertical, 60)
                #else
                    .padding(20)
                #endif
            } else {
                ContentUnavailableView("No audiobooks found", systemImage: "headphones")
            }
        }
        .navigationTitle(Text(verbatim: group?.name ?? "")).listeningTitleStyle()
    }
}

extension Listening {
    var resumeBook: Audiobook? {
        #if !os(tvOS)
            if current != nil { return nil }
        #endif
        return Audiobook.lastInProgress(in: books)
    }
}

struct HomeListening: View {
    let audio: Listening
    var keepCover = false
    @Environment(Playback.self) private var playback
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Group {
            if let book = audio.resumeBook {
                #if os(tvOS)
                    TVShelf(title: "Continue Listening") {
                        HStack(spacing: TVLayout.gap) {
                            resume(book)
                            collectionLink("All Audiobooks").fixedSize(horizontal: true, vertical: false)
                        }
                    }
                #else
                    VStack(alignment: .leading, spacing: 8) {
                        HomeSectionHeading(title: "Continue Listening") {
                            collectionLink("All Audiobooks")
                        }
                        resume(book)
                    }
                #endif
            } else {
                collectionLink("Audiobooks").font(.headline)
            }
        }
        .task(id: audio.connection?.connection) { await audio.refresh() }
    }

    private func resume(_ book: Audiobook) -> some View {
        Button {
            audio.start(book)
        } label: {
            #if os(tvOS)
                HStack(spacing: 32) {
                    BookCover(audio: audio, book: book, size: 184)
                    BookInfo(book: book, prominent: true)
                        .lineLimit(2)
                    Image(systemName: "play.circle.fill").font(.title).accessibilityHidden(true)
                }
                .padding(.vertical, 12)
                .frame(maxWidth: 1110, alignment: .leading)
                .contentShape(Rectangle())
            #else
                if type.isAccessibilitySize && keepCover {
                    BookInfo(book: book, largeCover: audio).contentShape(Rectangle())
                } else {
                    HStack(spacing: 14) {
                        if !type.isAccessibilitySize { BookCover(audio: audio, book: book, size: 70) }
                        BookInfo(book: book)
                        Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
            #endif
        }
        .listeningRowStyle()
        .disabled(playback.choice != nil)
        .accessibilityHint("Continue Listening")
        .accessibilityIdentifier("home.continueListening")
    }

    private func collectionLink(_ title: LocalizedStringKey) -> some View {
        Group {
            #if os(tvOS)
                NavigationLink {
                    ScrollView {
                        ListeningShelf(audio: audio).padding(.horizontal, TVLayout.margin).padding(.vertical, 60)
                    }.navigationTitle("Audiobooks").musicInset()
                } label: {
                    Label(title, systemImage: "headphones")
                }.listeningRowStyle()
            #else
                HomeCollection.audiobooks.link(title)
            #endif
        }
        .accessibilityIdentifier("home.audiobooks")
    }
}

struct ListeningShelf: View {
    let audio: Listening
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("browse.listening.individual") private var individual = false
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var width
    #endif

    @ViewBuilder private func resume(_ book: Audiobook) -> some View {
        #if os(tvOS)
            HStack(spacing: 52) {
                BookCover(audio: audio, book: book, size: 252)
                VStack(alignment: .leading, spacing: 34) {
                    BookInfo(book: book, prominent: true)
                    ListenButton(audio: audio, book: book, compact: true)
                }.frame(maxWidth: 760, alignment: .leading)
            }.padding(.bottom, 32)
        #else
            #if os(iOS)
                let narrow = width == .compact || type.isAccessibilitySize
            #else
                let narrow = type.isAccessibilitySize
            #endif
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 20))
            layout {
                BookCover(audio: audio, book: book, size: narrow ? 108 : 152)
                VStack(alignment: .leading, spacing: 16) {
                    BookInfo(book: book, prominent: true)
                    if !narrow { ListenButton(audio: audio, book: book, compact: true) }
                }.frame(maxWidth: 490, alignment: .leading)
            }
            if narrow { ListenButton(audio: audio, book: book) }
        #endif
    }

    var body: some View {
        let shelf = audio.shelf
        #if os(tvOS)
            let spacing: CGFloat = 40
        #else
            let spacing: CGFloat = 16
        #endif
        VStack(alignment: .leading, spacing: spacing) {
            if let issue = audio.catalogueIssue {
                Text(LocalizedStringKey(issue.localizedDescription)).foregroundStyle(.secondary)
                Button("Try Again") { Task { await audio.refresh(force: true) } }
            }
            if audio.saveIssue { Text("Couldn’t sync listening progress.").foregroundStyle(.secondary) }
            if let featured = audio.resumeBook { resume(featured) }
            if !shelf.series.isEmpty {
                BookHeading(title: Text("Shelf"), option: "Show All Individually", enabled: $individual)
            }
            if !individual && !shelf.series.isEmpty {
                BookGrid(audio: audio, series: shelf.series, singles: shelf.singles)
            } else if !audio.books.isEmpty {
                #if os(tvOS)
                    BookGrid(audio: audio, series: [], singles: audio.books)
                #else
                    BookRows(audio: audio, books: audio.books)
                #endif
            } else {
                if audio.refreshing { ProgressView().frame(maxWidth: .infinity, minHeight: 180) }
                else if audio.catalogueIssue == nil {
                    ContentUnavailableView {
                        Label("No audiobooks found", systemImage: "headphones")
                    } actions: {
                        Button("Refresh") { Task { await audio.refresh(force: true) } }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
            }
        }.task { await audio.refresh() }
    }
}

private func chapterLabel(_ chapter: ListeningSession.Chapter, in session: ListeningSession?, numbered: Bool = true) -> Text {
    let number = (session?.chapters.firstIndex { $0.id == chapter.id } ?? 0) + 1
    return chapterTitle(chapter, number: number, numbered: numbered)
}

private func chapterTitle(_ chapter: ListeningSession.Chapter, number: Int, numbered: Bool) -> Text {
    guard let name = chapter.title?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
        return Text("Chapter \(number)")
    }
    let lower = name.lowercased()
    if !numbered || name.first?.isNumber == true || lower.hasPrefix("chapter ") || lower.hasPrefix("kapitel ") {
        return Text(verbatim: name)
    }
    return Text("Chapter \(number) · \(name)")
}

struct ListeningAccessory: ViewModifier {
    @Bindable var audio: Listening
    @Environment(Library.self) private var library
    private var music: MusicPlayback { library.music }
    private var hasPlayer: Bool { audio.current != nil || music.visible }
    private var presented: Binding<Bool> {
        Binding(get: { music.expanded }, set: { music.expanded = $0 })
    }
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        #if os(tvOS)
            content
                .fullScreenCover(isPresented: presented) { MusicPlayerView(music: music).environment(\.locale, locale) }
                .safeAreaInset(edge: .bottom) {
                    if let book = audio.current, !audio.expanded {
                        TVListeningBar(audio: audio, book: book)
                    }
                }
                .onPlayPauseCommand {
                    if audio.current != nil, !audio.expanded { audio.perform(.toggle) }
                }
                .fullScreenCover(isPresented: $audio.expanded) {
                    if let book = audio.current {
                        ListeningPlayer(audio: audio, book: book)
                            .environment(\.locale, locale)
                            .onPlayPauseCommand { audio.perform(.toggle) }
                            .onExitCommand { audio.expanded = false }
                    }
                }
        #else
            Group {
                #if os(iOS)
                    if #available(iOS 26.1, *) {
                        content.tabViewBottomAccessory(isEnabled: hasPlayer) { mini }
                    } else {
                        content.safeAreaInset(edge: .bottom) {
                            if hasPlayer {
                                mini.padding(.horizontal).background(.regularMaterial, in: Capsule()).padding(.horizontal)
                            }
                        }
                    }
                #else
                    content.safeAreaInset(edge: .bottom, spacing: 0) {
                        if hasPlayer {
                            mini.padding(.horizontal, 12).padding(.vertical, 6).background(.bar)
                        }
                    }
                #endif
            }
            .sheet(isPresented: presented) { MusicPlayerView(music: music).environment(\.locale, locale) }
            .sheet(isPresented: $audio.expanded) {
                if let book = audio.current {
                    ListeningPlayer(audio: audio, book: book)
                        .environment(\.locale, locale)
                        #if os(macOS)
                            .frame(minWidth: 430, idealWidth: 500, minHeight: 420, idealHeight: 650)
                        #endif
                }
            }
        #endif
    }

    #if !os(tvOS)
        @ViewBuilder private var mini: some View {
            if music.visible { MusicMini(music: music) }
            else if let book = audio.current {
                let detail = audio.chapter.map { chapterLabel($0, in: audio.session) }
                    ?? book.author.map { Text(verbatim: $0) }
                HStack(spacing: 4) {
                    Button { audio.expanded = true } label: {
                        HStack {
                            BookCover(audio: audio, book: book, size: 38)
                            ViewThatFits(in: .vertical) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: book.title).font(.subheadline.bold())
                                    if let detail { detail.font(.caption).foregroundStyle(.secondary) }
                                }.fixedSize(horizontal: false, vertical: true)
                                Text(verbatim: book.title).font(.caption.bold())
                            }.lineLimit(1)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(verbatim: book.title))
                    .accessibilityValue(detail ?? Text(verbatim: ""))
                    .accessibilityIdentifier("listening.expand")
                    if audio.loading { ProgressView().frame(width: 44) }
                    else if audio.conflict == nil && audio.issue == nil {
                        BookToggle(audio: audio, size: 20)
                            .accessibilityIdentifier("listening.miniToggle")
                    }
                    Button { audio.stop() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Stop Listening").accessibilityIdentifier("listening.stop")
                }.buttonStyle(.plain).padding(.leading, 8).padding(.trailing, 4)
            }
        }
    #endif
}

#if os(tvOS)
    private struct TVListeningBar: View {
        let audio: Listening
        let book: Audiobook

        var body: some View {
            HStack(spacing: 30) {
                Button { audio.expanded = true } label: {
                    HStack(spacing: 18) {
                        BookCover(audio: audio, book: book, size: 72)
                        Text(verbatim: book.title).font(.callout.bold()).lineLimit(1)
                        Spacer(minLength: 10)
                        if audio.loading {
                            ProgressView()
                        } else if audio.issue != nil || audio.conflict != nil {
                            Image(systemName: "exclamationmark.circle").accessibilityLabel("Audiobook")
                        } else {
                            Text(verbatim: timecode(audio.position) + " / " + timecode(audio.duration))
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
                .buttonStyle(TVRowStyle(inset: 20))
                .accessibilityIdentifier("listening.expand")
                if !audio.loading, audio.issue == nil, audio.conflict == nil {
                    BookToggle(audio: audio, size: 34)
                        .accessibilityIdentifier("listening.miniToggle")
                }
                Button { audio.stop() } label: {
                    Label("Stop Listening", systemImage: "stop.fill").labelStyle(.iconOnly)
                }.accessibilityIdentifier("listening.stop")
            }
            .playbackButtonStyle()
            .frame(maxWidth: 1300)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .focusSection()
        }
    }
#endif

private struct BookToggle: View {
    let audio: Listening
    let size: CGFloat
    var body: some View {
        Button { audio.toggle() } label: {
            Image(systemName: audio.playing ? "pause.fill" : "play.fill")
                .font(.system(size: size)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(audio.playing ? "Pause" : "Play")
    }
}

private struct ListeningPlayer: View {
    let audio: Listening
    let book: Audiobook
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var type
    @State private var scrubbing: Double?
    @State private var chapters = false
    #if os(tvOS)
        @FocusState private var toggleFocused: Bool
        @State private var focusedSession: UUID?
    #endif

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                ScrollView {
                    Group {
                        #if os(tvOS)
                            HStack(spacing: 136) {
                                cover(size: min(550, space.size.width * 0.32))
                                VStack(spacing: 48) {
                                    title
                                    controls
                                }.frame(width: min(860, space.size.width * 0.49))
                            }
                        #else
                            VStack(spacing: 22) {
                                cover(size: min(space.size.width * 0.68, max(120, space.size.height * 0.35)))
                                title
                                controls
                            }
                        #endif
                    }
                    .padding(.horizontal, 28).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
            }
            .background(LinearGradient(colors: [Color(red: 0.12, green: 0.34, blue: 0.39),
                Color(red: 0.03, green: 0.12, blue: 0.16)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            #if os(tvOS)
                .toolbar(.hidden, for: .navigationBar)
            #else
                .navigationTitle("Audiobook").listeningTitleStyle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { audio.expanded = false } label: {
                            Label("Minimize Player", systemImage: "chevron.down")
                        }
                        .accessibilityIdentifier("listening.collapse")
                        #if os(macOS)
                            .labelStyle(.titleOnly)
                            .keyboardShortcut(.cancelAction)
                        #else
                            .labelStyle(.iconOnly)
                        #endif
                    }
                }
            #endif
        }
        .tint(.white).preferredColorScheme(.dark)
    }

    private func cover(size: CGFloat) -> some View {
        BookCover(audio: audio, book: book, size: size)
            .id(audio.generation)
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }

    private var title: some View {
        VStack(spacing: 8) {
            #if os(tvOS)
                if let series = book.series, let number = series.sequence {
                    Text("\(series.name) · \(Text("Episode \(number)"))").font(.callout).foregroundStyle(.secondary)
                }
                Text(verbatim: book.episodeTitle).font(.title.bold())
            #else
                Text(verbatim: book.title).font(.title.bold())
            #endif
            if let author = book.author { Text(verbatim: author) }
            if let name = book.narrator, !name.isEmpty { Text("Narrated by \(name)").font(.subheadline) }
        }.multilineTextAlignment(.center)
    }

    @ViewBuilder private var controls: some View {
        if let issue = audio.issue {
            Text(LocalizedStringKey(issue.localizedDescription)).multilineTextAlignment(.center)
            Button("Try Again") { audio.retry() }.buttonStyle(.bordered).controlSize(.large)
            Button("Cancel") { audio.stop() }
        } else if let local = audio.conflict {
            Text("Where would you like to continue?")
            choice("On This Device", local.position)
            if let remote = audio.session?.progress { choice("On the Server", remote) }
            Button("Cancel") { audio.stop() }
        } else if let session = audio.session {
            if let next = audio.nextEpisode {
                Button { audio.start(next) } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Next Episode").font(.headline)
                            if let number = next.series?.sequence {
                                Text("\(Text("Episode \(number)")) · \(next.episodeTitle)").font(.subheadline)
                            } else {
                                Text(verbatim: next.episodeTitle).font(.subheadline)
                            }
                        }
                    } icon: { Image(systemName: "forward.end.fill") }
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("listening.next")
            }
            transport
            actions(session)
            if audio.saveIssue { Text("Couldn’t sync listening progress.").font(.footnote) }
        } else if audio.current != nil {
            ProgressView("Opening audiobook…")
            Button("Cancel") { audio.stop() }
        }
    }

    private func choice(_ label: LocalizedStringKey, _ position: ListeningPosition) -> some View {
        Button { audio.begin(at: position.resume) } label: {
            HStack {
                Text(label)
                Spacer()
                if position.finished { Text("Finished") }
                else { Text(verbatim: timecode(position.seconds)).monospacedDigit() }
            }
        }.buttonStyle(.bordered).controlSize(.large)
    }

    @ViewBuilder private var transport: some View {
        let start = audio.chapter?.start ?? 0
        let end = audio.chapter?.end ?? audio.duration
        let time = scrubbing ?? audio.position
        VStack(spacing: 4) {
            #if os(tvOS)
                if let chapter = audio.chapter {
                    chapterLabel(chapter, in: audio.session).font(.headline).multilineTextAlignment(.center).padding(.bottom, 12)
                }
                ProgressView(value: min(max(time - start, 0), end - start), total: end - start)
                    .progressViewStyle(.linear)
                    .accessibilityLabel("Playback position")
                    .accessibilityValue(timecode(time - start))
            #else
                Group {
                    if let chapter = audio.chapter { chapterLabel(chapter, in: audio.session) }
                    else { Text("Whole Audiobook") }
                }.font(.headline).multilineTextAlignment(.center)
                Slider(value: Binding(get: { min(max(time, start), end) }, set: { scrubbing = $0 }),
                    in: start...end, onEditingChanged: { editing in
                        if !editing, let scrubbing { audio.seek(scrubbing); self.scrubbing = nil }
                    })
                    .accessibilityLabel("Playback position")
                    .accessibilityValue(timecode(time - start))
                    .accessibilityAdjustableAction { direction in audio.seek(time + (direction == .increment ? 15 : -15)) }
            #endif
            HStack {
                Text(verbatim: timecode(time - start))
                Spacer()
                Text(verbatim: "−" + timecode(end - time))
            }.font(.caption.monospacedDigit())
        }
        HStack(spacing: 42) {
            Button { audio.seek(audio.position - 15) } label: {
                Image(systemName: "gobackward.15").frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }.accessibilityLabel("Back 15 seconds").accessibilityIdentifier("listening.back")
            if audio.loading { ProgressView().frame(width: 56, height: 56) }
            else {
                BookToggle(audio: audio, size: 44).frame(width: 56, height: 56)
                    .accessibilityIdentifier("listening.toggle")
                    #if os(macOS)
                        .keyboardShortcut(.space, modifiers: [])
                    #elseif os(tvOS)
                        .focused($toggleFocused)
                        .task {
                            guard focusedSession != audio.generation else { return }
                            focusedSession = audio.generation
                            toggleFocused = true
                        }
                    #endif
            }
            Button { audio.seek(audio.position + 30) } label: {
                Image(systemName: "goforward.30").frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }.accessibilityLabel("Forward 30 seconds").accessibilityIdentifier("listening.forward")
        }
        #if os(tvOS)
            .font(.title2).playbackButtonStyle().buttonBorderShape(.circle)
        #else
            .font(.title).buttonStyle(.plain)
        #endif
    }

    private func rate(_ value: Float) -> String { value.formatted(.number.locale(locale)) + "×" }

    private func actions(_ session: ListeningSession) -> some View {
        #if os(tvOS)
            let layout = HStackLayout(spacing: 36)
        #else
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout())
        #endif
        return layout {
            Menu {
                Picker("Speed", selection: Binding(get: { audio.speed }, set: audio.changeSpeed)) {
                    ForEach([Float(0.75), 1, 1.25, 1.5, 1.75, 2], id: \.self) { speed in
                        Text(verbatim: rate(speed)).tag(speed)
                    }
                }
            } label: {
                #if os(tvOS)
                    Text(verbatim: rate(audio.speed)).accessibilityLabel("Speed").accessibilityValue(rate(audio.speed))
                #else
                    VStack(spacing: 10) {
                        Text(verbatim: rate(audio.speed)).font(.title3.bold())
                        Text("Speed")
                    }.frame(maxWidth: .infinity, minHeight: 54)
                #endif
            }.tint(audio.speed == 1 ? .white : .yellow)
            .accessibilityIdentifier("listening.speed")
            if !session.chapters.isEmpty {
                Button { chapters = true } label: {
                    #if os(tvOS)
                        Label("Chapters", systemImage: "list.bullet").labelStyle(.iconOnly)
                    #else
                        VStack(spacing: 10) {
                            Image(systemName: "list.bullet").font(.title2)
                            Text("Chapters")
                        }.frame(maxWidth: .infinity, minHeight: 54)
                    #endif
                }.accessibilityIdentifier("listening.chapters")
                .sheet(isPresented: $chapters) {
                    NavigationStack {
                        List(session.chapters) { chapter in
                            Button {
                                audio.seek(chapter.start)
                                chapters = false
                            } label: {
                                HStack {
                                    chapterLabel(chapter, in: session, numbered: false)
                                    Spacer()
                                    if chapter.id == audio.chapter?.id { Image(systemName: "checkmark") }
                                    Text(verbatim: timecode(chapter.start)).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }.accessibilityAddTraits(chapter.id == audio.chapter?.id ? .isSelected : [])
                        }
                        .navigationTitle("Chapters").listeningTitleStyle()
                        .toolbar { Button("Done") { chapters = false } }
                    }
                    .environment(\.locale, locale)
                    #if os(iOS)
                        .presentationDetents([.medium, .large])
                    #elseif os(macOS)
                        .frame(minWidth: 390, minHeight: 340)
                    #endif
                }
            }
            Menu {
                if audio.timerEnd != nil || audio.chapterEnd != nil { Button("Turn Off Timer") { audio.cancelTimer() } }
                if audio.chapter != nil { Button("End of Chapter") { audio.sleepAtChapterEnd() } }
                ForEach([10, 15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) min") { audio.sleepAfter(minutes) }
                }
            } label: {
                #if os(tvOS)
                    if let end = audio.timerEnd { Text(end, style: .timer).monospacedDigit().frame(width: 132) }
                    else { Label("Timer", systemImage: "timer").labelStyle(.iconOnly) }
                #else
                    VStack(spacing: 10) {
                        Image(systemName: "timer").font(.title2)
                        if let end = audio.timerEnd { Text(end, style: .timer).monospacedDigit() }
                        else if audio.chapterEnd != nil { Text("End of Chapter") }
                        else { Text("Timer") }
                    }.frame(maxWidth: .infinity, minHeight: 54)
                #endif
            }.tint(audio.timerEnd != nil || audio.chapterEnd != nil ? .yellow : .white)
            .accessibilityIdentifier("listening.timer")
            #if os(tvOS)
                Button { audio.stop() } label: {
                    Label("Stop Listening", systemImage: "stop.fill").labelStyle(.iconOnly)
                }.accessibilityIdentifier("listening.stop")
            #endif
        }.font(.subheadline).padding(.vertical, 12)
        #if os(tvOS)
            .playbackButtonStyle().buttonBorderShape(.capsule)
        #elseif os(macOS)
            .menuStyle(.borderlessButton)
        #endif
    }
}

#if !os(tvOS)
    struct BookDownloadControls: View {
        let audio: Listening
        let book: Audiobook
        var showBook: (() -> Void)?
        @Environment(Playback.self) private var playback
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.locale) private var locale
        @State private var plan: BookDownload?
        @State private var confirming = false
        @State private var removing = false
        @State private var unavailable = false
        @State private var retry = 0

        private func size(_ bytes: Int64) -> String {
            bytes.formatted(.byteCount(style: .file).locale(locale))
        }

        var body: some View {
            let copy = audio.downloads[book.id]
            let active = audio.transfers[book.id] != nil
            let received = audio.downloadedBytes[book.id] ?? 0
            VStack(alignment: .leading, spacing: 8) {
                if let copy, !copy.matches(book) {
                    NavigationLink {
                        SavedBookDetail(audio: audio, id: copy.id)
                    } label: {
                        Text("View Saved Edition").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("book.savedEdition")
                    Text("To download this edition, first remove the saved one.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let copy {
                    savedRow(copy, active: active, received: received)
                } else if active {
                    ProgressView("Preparing download…")
                } else if let plan {
                    Button { confirming = true } label: {
                        Label {
                            Text(verbatim: locale.label("Download Audiobook") + " · " + size(plan.bytes))
                        } icon: { Image(systemName: "arrow.down.circle") }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("book.download")
                    .confirmationDialog("Download Audiobook", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Download Audiobook") { audio.download(plan) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        #if os(iOS)
                            let message = locale.label("You can switch apps while Kater saves all audio files and chapters.")
                        #else
                            let message = locale.label("Keep Kater open while all audio files and chapters are saved.")
                        #endif
                        Text(verbatim: book.title + " · " + size(plan.bytes) + "\n" + message)
                    }
                } else if unavailable {
                    Text("This audiobook can’t be downloaded right now.").foregroundStyle(.secondary)
                    Button("Try Again") { retry += 1 }.buttonStyle(.bordered)
                } else {
                    ProgressView("Checking download size…")
                }
                if let error = audio.downloadIssues[book.id], copy?.matches(book) != false {
                    Label(LocalizedStringKey(error), systemImage: "exclamationmark.triangle")
                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: retry) {
                guard copy == nil else { return }
                unavailable = false
                do { plan = try await audio.downloadInfo(book) }
                catch { if !Task.isCancelled { unavailable = true } }
            }
            .onChange(of: copy?.id) { old, new in
                if old != nil && new == nil { plan = nil; retry += 1 }
            }
            .confirmationDialog("Remove this download from the device?", isPresented: $removing, titleVisibility: .visible, presenting: copy) { copy in
                Button("Remove Download", role: .destructive) {
                    Task { await audio.removeDownload(copy) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { copy in
                if audio.listed(copy.savedBook) {
                    Text("The audiobook stays on the server. Your listening position is kept.")
                } else {
                    Text("You may not be able to download this edition again. Your listening position is kept.")
                }
            }
        }

        private func savedRow(_ copy: BookDownload, active: Bool, received: Int64) -> some View {
            let accessible = audio.catalogueIssue != .rejected && audio.books.contains { $0.id == book.id }
            let stack = type.isAccessibilitySize
            let layout = stack
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            return layout {
                if let showBook, accessible {
                    Button(action: showBook) {
                        summary(copy, active: active, received: received, accessible: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open Audiobook")
                } else {
                    summary(copy, active: active, received: received, accessible: accessible)
                }
                HStack(spacing: 0) {
                    if accessible, copy.finished, showBook != nil {
                        Button { audio.start(book) } label: {
                            Label((book.progress?.resume ?? 0) > 0 ? "Continue Listening" : "Listen",
                                  systemImage: "play.fill")
                                .labelStyle(.iconOnly).font(.title3)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityValue(Text(verbatim: book.title))
                        .accessibilityIdentifier("download.listen")
                        .disabled(playback.choice != nil)
                    } else if accessible && !copy.finished && (active || audio.listed(book)) {
                        Button {
                            if active { audio.pauseDownload(book.id) } else { audio.download(copy) }
                        } label: {
                            Label(active ? "Pause" : "Resume", systemImage: active ? "pause.circle" : "arrow.down.circle")
                                .labelStyle(.iconOnly).font(.title2)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityValue(Text(verbatim: book.title))
                    }
                    Menu {
                        Button(role: .destructive) { removing = true } label: {
                            Label(copy.finished ? "Delete Download" : "Cancel Download", systemImage: "trash")
                        }
                        .disabled(audio.current?.recording.matches(book.recording) == true)
                    } label: {
                        Label("Download Options", systemImage: "ellipsis")
                            .labelStyle(.iconOnly).font(.headline)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .accessibilityValue(Text(verbatim: book.title))
                    .accessibilityIdentifier("book.downloadOptions")
                }
            }
        }

        private func summary(_ copy: BookDownload, active: Bool, received: Int64, accessible: Bool) -> some View {
            HStack(spacing: 12) {
                if showBook != nil && !type.isAccessibilitySize {
                    BookCover(audio: audio, book: book, size: 52)
                }
                VStack(alignment: .leading, spacing: 4) {
                    if showBook != nil {
                        Text(verbatim: book.title).font(.headline)
                            .lineLimit(type.isAccessibilitySize ? nil : 2)
                    }
                    Group {
                        if !accessible {
                            Text("Unavailable on this device")
                        } else if showBook != nil && copy.finished && !audio.listed(book) {
                            Text("Saved Edition")
                        } else if copy.finished, showBook != nil {
                            Text(verbatim: [book.author ?? "", size(copy.bytes)].filter { !$0.isEmpty }.joined(separator: " · "))
                        } else if copy.finished {
                            Label {
                                Text(verbatim: locale.label("Available Offline") + " · " + size(copy.bytes))
                            } icon: { Image(systemName: "checkmark.circle.fill") }
                        } else if !active && !audio.listed(book) {
                            Text("This download is incomplete.")
                        } else {
                            Text(active ? (received >= copy.bytes ? "Verifying…" : "Downloading") : "Paused")
                            ProgressView(value: Double(received), total: Double(copy.bytes))
                                .accessibilityLabel("Download progress")
                            Text("\(size(received)) of \(size(copy.bytes))").monospacedDigit()
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
    }
#endif
