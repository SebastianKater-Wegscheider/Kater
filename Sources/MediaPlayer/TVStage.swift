#if os(tvOS)
    import MediaCore
    import SwiftUI

    struct TVSidebar: ViewModifier {
        func body(content: Content) -> some View {
            if #available(tvOS 27, *) {
                content.tabViewSidebarHeader {
                    HStack(spacing: 4) {
                        Image("KaterMark").renderingMode(.template).resizable().scaledToFit()
                            .frame(width: 65, height: 65).accessibilityHidden(true)
                        Text("Kater").font(.title3.bold())
                    }.padding(.bottom, 24)
                }
            } else {
                content
            }
        }
    }

    /// The content column respects the TV safe area. Only the image extends into overscan.
    enum TVLayout {
        static let margin: CGFloat = 90
        static let station: CGFloat = 380
        static let gap: CGFloat = 38
        static let tile: CGFloat = 392
        static let corner: CGFloat = 16
    }

    /// Text rows need one contrast change across titles, counts, progress and
    /// logos. tvOS supplies focus movement, the remote click and accessibility.
    struct TVRowStyle: ButtonStyle {
        var inset: CGFloat = 0
        var background: Color = Color(white: 0.145)

        func makeBody(configuration: Configuration) -> some View {
            Row(configuration: configuration, inset: inset, background: background)
        }

        private struct Row: View {
            @Environment(\.isFocused) private var focused
            @Environment(\.accessibilityReduceMotion) private var reduceMotion
            @Environment(\.colorSchemeContrast) private var contrast
            let configuration: Configuration
            let inset: CGFloat
            let background: Color

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: TVLayout.corner, style: .continuous)
                configuration.label
                    .padding(.horizontal, inset)
                    .padding(.vertical, inset == 0 ? 0 : 14)
                    .foregroundStyle(focused ? Color.black : Color.white)
                    .environment(\.colorScheme, focused ? .light : .dark)
                    .background(focused ? Color.white : background, in: shape)
                    .overlay { if contrast == .increased { shape.strokeBorder(.white.opacity(0.7), lineWidth: 2) } }
                    .contentShape(shape)
                    .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.985 : focused ? 1.018 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: focused)
            }
        }
    }

    private struct StageHeight: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = max(value, nextValue())
        }
    }

    private struct StageSnap: ScrollTargetBehavior {
        let height: CGFloat

        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            guard context.axes.contains(.vertical), height > 0 else { return }
            target.rect.origin.y = CatalogueLayout.snapTarget(
                from: context.originalTarget.rect.minY, to: target.rect.minY, hero: height,
                limit: context.contentSize.height - context.containerSize.height)
        }
    }

    private struct StageFocus: Equatable {
        let page: Namespace.ID
        let inHero: Bool
    }

    private extension FocusedValues {
        @Entry var stageFocus: StageFocus?
    }

    private extension EnvironmentValues {
        @Entry var stagePage: Namespace.ID?
    }

    struct TVStageScroll: ViewModifier {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
        @State private var height: CGFloat = 0
        @State private var position = ScrollPosition(edge: .top)
        @Namespace private var page
        @FocusedValue(\.stageFocus) private var focus

        func body(content: Content) -> some View {
            let enabled = !reduceMotion && !voiceOver && height > 0
            content
                .environment(\.stagePage, page)
                .focusedValue(\.stageFocus, StageFocus(page: page, inHero: false))
                .onPreferenceChange(StageHeight.self) { height = $0 }
                .scrollPosition($position)
                .scrollTargetBehavior(StageSnap(height: enabled ? height : 0))
                .onChange(of: focus) { previous, current in
                    // A remote press can focus an already-visible tile without
                    // generating a scroll target. Only follow a change of region
                    // on this page, never a sidebar or a navigation transition.
                    guard enabled, let previous, let current, previous.page == page, current.page == page,
                        previous.inHero != current.inHero else { return }
                    withAnimation(.easeInOut(duration: 0.32)) {
                        position.scrollTo(y: current.inHero ? 0 : height)
                    }
                }
        }
    }

    struct TVStage<Pages: View>: View {
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        @Environment(\.stagePage) private var page
        @FocusState private var playFocused: Bool
        let film: Film
        @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
        let title: Catalogue.Title?
        var detail = false
        var info: TitleInfo?
        var images: [ArtworkKey]?
        let play: (Film) -> Void
        @ViewBuilder let pages: () -> Pages

        private var action: String {
            let verb = film.position > 0 ? "Resume" : film.played == true ? "Replay" : "Play"
            return [locale.label(verb), film.episode].compactMap { $0 }.joined(separator: " ")
        }

        private var metadata: String {
            let cached = library.discovery.metadata[film.scopedTitleID]
            let genres = (info?.genres ?? cached?.genres ?? []).prefix(2).joined(separator: ", ")
            let year = info?.year ?? cached?.year ?? film.year
            return [
                genres, year.map(String.init), detail && film.isEpisode ? title.map(locale.detail) : locale.runningTime(film),
                info?.rating,
            ]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   ·   ")
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                Spacer(minLength: 80)
                VStack(alignment: .leading, spacing: 14) {
                    HeroTitle(text: film.name)
                        .frame(maxWidth: 870, alignment: .leading)
                    if !metadata.isEmpty {
                        Text(metadata).font(.callout.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    if film.isEpisode && !detail {
                        Text(film.subtitle).font(.body.weight(.medium)).lineLimit(2)
                    } else if let summary = info?.overview ?? (film.isEpisode ? nil : film.overview), !summary.isEmpty {
                        Text(summary).font(.body).lineLimit(2).lineSpacing(2)
                    }
                }
                .frame(maxWidth: 920, alignment: .leading)
                .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 5)
                .id(film.id).transition(.opacity)

                HStack(spacing: 28) {
                    Button {
                        play(film)
                    } label: {
                        Label(action, systemImage: "play.fill").font(.headline)
                            .padding(.horizontal, 12)
                    }
                    .buttonBorderShape(.capsule)
                    .focused($playFocused)
                    .accessibilityIdentifier(detail ? "title.play" : "featured.play")
                    .accessibilityValue(film.name + ", " + film.subtitle)
                    .contextMenu { FilmActions(film: film) }

                    if let title {
                        if !detail {
                            NavigationLink(value: TitleRoute(id: title.id)) {
                                Label("Details", systemImage: "info.circle").labelStyle(.iconOnly)
                            }
                            .buttonBorderShape(.circle)
                            .accessibilityLabel("Details for \(title.name)")
                            .accessibilityIdentifier("featured.details")
                            let saved = library.isSaved(title)
                            Button {
                                Task {
                                    do { try await library.toggleSaved(title) } catch {
                                        library.actionError = error.localizedDescription
                                    }
                                }
                            } label: {
                                Image(systemName: saved ? "checkmark" : "plus")
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .buttonBorderShape(.circle)
                            .disabled(library.saving.contains(title.id))
                            .accessibilityLabel(saved ? "Remove from Watchlist" : "Add to Watchlist")
                            .accessibilityHint("Updates Jellyfin favourites")
                            .accessibilityIdentifier("featured.watchlist")
                        } else {
                            TitleMenu(title: title)
                        }
                    }
                    Spacer()
                    pages()
                }.playbackButtonStyle().controlSize(.large).focusSection()
            }
            .defaultFocus($playFocused, true)
            .focusedValue(\.stageFocus, page.map { StageFocus(page: $0, inHero: true) })
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, minHeight: 566, alignment: .bottomLeading)
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: StageHeight.self, value: geo.size.height)
                }
            }
            .background {
                LibraryImage(film: film,
                    keys: images ?? ArtworkKey.images(for: film, cinematic: true, hideSpoilers: hideSpoilers), seed: film.titleItemID,
                    fitBackdrop: true
                )
                .id(film.id).transition(.opacity)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(contrast == .increased ? 0.98 : 0.86), location: 0),
                            .init(color: .black.opacity(contrast == .increased ? 0.9 : 0.60), location: 0.48),
                            .init(color: .clear, location: 0.77),
                        ], startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.50),
                            .init(color: .black.opacity(0.26), location: 0.75),
                            .init(color: .black, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                }
                .padding(.horizontal, -TVLayout.margin)
                .padding(.bottom, -124)
                .allowsHitTesting(false)
            }
        }
    }

    struct TVPages: View {
        let index: Int
        let count: Int
        let move: (Int) -> Void

        var body: some View {
            HStack(spacing: 22) {
                Button {
                    move(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous highlight")
                HStack(spacing: 11) {
                    ForEach(0..<count, id: \.self) { position in
                        Circle().fill(.white.opacity(index == position ? 1 : 0.4)).frame(width: 11, height: 11)
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(index + 1) of \(count)")
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next highlight").accessibilityIdentifier("highlight.next")
            }
            .buttonBorderShape(.circle).controlSize(.small)
        }
    }
#endif
