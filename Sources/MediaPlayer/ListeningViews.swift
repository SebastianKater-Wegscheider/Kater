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
                Image(systemName: "headphones").font(.system(size: size * 0.37)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: book.id) {
            artwork = nil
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

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: book.title).font(prominent ? .title3.bold() : .headline)
            if let author = book.author, !author.isEmpty {
                Text(verbatim: author).font(.subheadline).foregroundStyle(.secondary)
            }
            let start = min(book.progress?.resume ?? 0, book.duration)
            let remaining = Duration.seconds(book.duration - start).formatted(
                .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .up)).locale(locale))
            Group {
                if book.progress?.finished == true { Label("Finished", systemImage: "checkmark") }
                else if start > 0 { Text("\(remaining) left") }
                else { Text(verbatim: remaining) }
            }.font(.subheadline).foregroundStyle(.secondary)
            if start > 0 {
                ProgressView(value: start, total: book.duration)
                    #if os(tvOS)
                        .tint(.primary)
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
    var body: some View {
        Button {
            audio.start(book)
        } label: {
            Text((book.progress?.resume ?? 0) > 0 ? "Continue Listening" : "Listen")
                .font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .disabled(playback.choice != nil)
        .accessibilityIdentifier("listening.play")
    }
}

struct BookRows: View {
    let audio: Listening
    let books: [Audiobook]
    var body: some View {
        #if os(tvOS)
            let gap: CGFloat = 24
        #else
            let gap: CGFloat = 0
        #endif
        LazyVStack(spacing: gap) {
            ForEach(books) { book in
                NavigationLink {
                    ScrollView {
                        VStack(spacing: 22) {
                            BookCover(audio: audio, book: book, size: 212)
                            BookInfo(book: book, prominent: true)
                            if let narrator = book.narrator, !narrator.isEmpty {
                                Text("Narrated by \(narrator)").frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ListenButton(audio: audio, book: book)
                        }.padding(24)
                    }
                    .navigationTitle("Audiobook").listeningTitleStyle()
                } label: {
                    HStack(spacing: 14) {
                        BookCover(audio: audio, book: book, size: 70)
                        BookInfo(book: book)
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                    }.padding(.vertical, 10).contentShape(Rectangle())
                }.listeningRowStyle()
                #if !os(tvOS)
                    if book.id != books.last?.id { Divider().padding(.leading, 84) }
                #endif
            }
        }
    }
}

private extension Listening {
    var resumeBook: Audiobook? {
        #if !os(tvOS)
            if current != nil { return nil }
        #endif
        return Audiobook.lastInProgress(in: books)
    }
}

struct HomeListening: View {
    let audio: Listening
    @Environment(Playback.self) private var playback
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let book = audio.resumeBook {
                #if os(tvOS)
                    Text("Continue Listening").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 16)
                #else
                    HomeSectionHeading(title: "Continue Listening") {
                        collectionLink("All Audiobooks")
                    }
                #endif
                Button {
                    audio.start(book)
                } label: {
                    HStack(spacing: 14) {
                        if !type.isAccessibilitySize { BookCover(audio: audio, book: book, size: 70) }
                        BookInfo(book: book)
                        Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .listeningRowStyle()
                .disabled(playback.choice != nil)
                .accessibilityHint("Continue Listening")
                .accessibilityIdentifier("home.continueListening")
                #if os(tvOS)
                    collectionLink("All Audiobooks").padding(.top, 16)
                #endif
            } else {
                collectionLink("Audiobooks").font(.headline)
            }
        }
        .task(id: audio.connection?.connection) { await audio.refresh() }
    }

    private func collectionLink(_ title: LocalizedStringKey) -> some View {
        Group {
            #if os(tvOS)
                NavigationLink {
                    ScrollView {
                        ListeningShelf(audio: audio).padding(.horizontal, TVLayout.margin).padding(.vertical, 60)
                    }.navigationTitle("Audiobooks")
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
    var body: some View {
        let featured = audio.resumeBook
        let others = audio.books.filter { $0.id != featured?.id && $0.id != audio.current?.id }
        VStack(alignment: .leading, spacing: 16) {
            if let issue = audio.catalogueIssue {
                Text(LocalizedStringKey(issue.localizedDescription)).foregroundStyle(.secondary)
                Button("Try Again") { Task { await audio.refresh(force: true) } }
            }
            if audio.saveIssue { Text("Couldn’t sync listening progress.").foregroundStyle(.secondary) }
            if let featured {
                Text("Last Played").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    BookCover(audio: audio, book: featured, size: 112)
                    BookInfo(book: featured, prominent: true)
                }
                ListenButton(audio: audio, book: featured).padding(.bottom, 8)
            }
            if !others.isEmpty {
                Text(featured == nil && audio.current == nil ? "Audiobooks" : "More Audiobooks")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                BookRows(audio: audio, books: others)
            } else if audio.books.isEmpty {
                if audio.refreshing { ProgressView().frame(maxWidth: .infinity, minHeight: 180) }
                else if audio.catalogueIssue == nil {
                    ContentUnavailableView {
                        Label("No audiobooks found", systemImage: "headphones")
                    } actions: {
                        Button("Refresh") { Task { await audio.refresh(force: true) } }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
            } else if let book = audio.current {
                Button { audio.expanded = true } label: {
                    Label(book.title, systemImage: "headphones")
                }
            }
        }.task { await audio.refresh() }
    }
}

private func chapterLabel(_ chapter: ListeningSession.Chapter, in session: ListeningSession?, numbered: Bool = true) -> Text {
    let number = (session?.chapters.firstIndex { $0.id == chapter.id } ?? 0) + 1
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
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        #if os(tvOS)
            content.fullScreenCover(isPresented: $audio.expanded, onDismiss: { audio.stop() }) {
                if let book = audio.current {
                    ListeningPlayer(audio: audio, book: book)
                        .environment(\.locale, locale)
                        .onPlayPauseCommand { audio.perform(.toggle) }
                        .onExitCommand { audio.stop() }
                }
            }
        #else
            Group {
                #if os(iOS)
                    if #available(iOS 26.1, *) {
                        content.tabViewBottomAccessory(isEnabled: audio.current != nil) { mini }
                    } else {
                        content.safeAreaInset(edge: .bottom) {
                            if audio.current != nil {
                                mini.padding(.horizontal).background(.regularMaterial, in: Capsule()).padding(.horizontal)
                            }
                        }
                    }
                #else
                    content.safeAreaInset(edge: .bottom, spacing: 0) {
                        if audio.current != nil {
                            mini.padding(.horizontal, 12).padding(.vertical, 6).background(.bar)
                        }
                    }
                #endif
            }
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
            if let book = audio.current {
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
                    VStack(spacing: 22) {
                        #if os(tvOS)
                            let coverHeight = space.size.height * 0.25
                        #else
                            let coverHeight = space.size.height * 0.35
                        #endif
                        BookCover(audio: audio, book: book, size: min(space.size.width * 0.68, max(120, coverHeight)))
                            .id(audio.generation)
                            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                        VStack(spacing: 6) {
                            Text(verbatim: book.title).font(.title.bold())
                            if let author = book.author { Text(verbatim: author) }
                            if let name = book.narrator, !name.isEmpty { Text("Narrated by \(name)").font(.subheadline) }
                        }.multilineTextAlignment(.center)
                        if let issue = audio.issue {
                            Text(LocalizedStringKey(issue.localizedDescription)).multilineTextAlignment(.center)
                            Button("Try Again") { audio.start(book) }.buttonStyle(.bordered).controlSize(.large)
                            Button("Cancel") { audio.stop() }
                        } else if let local = audio.conflict {
                            Text("Where would you like to continue?")
                            choice("On This Device", local.position)
                            if let remote = audio.session?.progress { choice("On the Server", remote) }
                            Button("Cancel") { audio.stop() }
                        } else if let session = audio.session {
                            transport
                            actions(session)
                            #if os(tvOS)
                                Button("Stop Listening") { audio.stop() }
                                    .accessibilityIdentifier("listening.stop")
                            #endif
                            if audio.saveIssue { Text("Couldn’t sync listening progress.").font(.footnote) }
                        } else if audio.current != nil {
                            ProgressView("Opening audiobook…")
                            Button("Cancel") { audio.stop() }
                        }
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
            Group {
                if let chapter = audio.chapter { chapterLabel(chapter, in: audio.session) }
                else { Text("Whole Audiobook") }
            }.font(.headline).multilineTextAlignment(.center)
            #if os(tvOS)
                ProgressView(value: min(max(time - start, 0), end - start), total: end - start)
                    .progressViewStyle(.linear)
                    .accessibilityLabel("Playback position")
                    .accessibilityValue(timecode(time - start))
            #else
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
            .font(.title2)
        #else
            .font(.title).buttonStyle(.plain)
        #endif
    }

    private func rate(_ value: Float) -> String { value.formatted(.number.locale(locale)) + "×" }

    private func actions(_ session: ListeningSession) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout())
        return layout {
            Menu {
                Picker("Speed", selection: Binding(get: { audio.speed }, set: audio.changeSpeed)) {
                    ForEach([Float(0.75), 1, 1.25, 1.5, 1.75, 2], id: \.self) { speed in
                        Text(verbatim: rate(speed)).tag(speed)
                    }
                }
            } label: {
                VStack(spacing: 10) {
                    Text(verbatim: rate(audio.speed)).font(.title3.bold())
                    Text("Speed")
                }.frame(maxWidth: .infinity, minHeight: 54)
            }.tint(audio.speed == 1 ? .white : .yellow)
            .accessibilityIdentifier("listening.speed")
            if !session.chapters.isEmpty {
                Button { chapters = true } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "list.bullet").font(.title2)
                        Text("Chapters")
                    }.frame(maxWidth: .infinity, minHeight: 54)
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
                VStack(spacing: 10) {
                    Image(systemName: "timer").font(.title2)
                    if let end = audio.timerEnd { Text(end, style: .timer).monospacedDigit() }
                    else if audio.chapterEnd != nil { Text("End of Chapter") }
                    else { Text("Timer") }
                }.frame(maxWidth: .infinity, minHeight: 54)
            }.tint(audio.timerEnd != nil || audio.chapterEnd != nil ? .yellow : .white)
            .accessibilityIdentifier("listening.timer")
        }.font(.subheadline).padding(.vertical, 12)
        #if os(macOS)
            .menuStyle(.borderlessButton)
        #endif
    }
}
