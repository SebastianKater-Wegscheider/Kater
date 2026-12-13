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
        static let gap: CGFloat = 38
        static let tile: CGFloat = 392
        static let corner: CGFloat = 16
    }

    struct TVStage<Pages: View>: View {
        @Environment(Library.self) private var library
        @Environment(\.dynamicTypeSize) private var type
        @FocusState private var playFocused: Bool
        let film: Film
        let title: Catalogue.Title?
        var detail = false
        var info: TitleInfo?
        var images: [ArtworkKey]?
        let play: (Film) -> Void
        @ViewBuilder let pages: () -> Pages

        private var action: String {
            let verb = film.position > 0 ? "Resume" : film.played == true ? "Replay" : "Play"
            return [verb, film.episode].compactMap { $0 }.joined(separator: " ")
        }

        private var metadata: String {
            let cached = library.discovery.metadata[film.titleItemID]
            let genres = (info?.genres ?? cached?.genres ?? []).prefix(2).joined(separator: ", ")
            let year = info?.year ?? cached?.year ?? film.year
            return [
                genres, year.map(String.init), detail && film.isEpisode ? title?.detail : film.runningTime,
                info?.rating,
            ]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   ·   ")
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                Spacer(minLength: 80)
                VStack(alignment: .leading, spacing: 14) {
                    Text(film.name)
                        .font(type.isAccessibilitySize ? .largeTitle.bold() : .system(size: 84, weight: .bold))
                        .lineLimit(type.isAccessibilitySize ? nil : 2)
                        .minimumScaleFactor(0.58)
                        .frame(maxWidth: 870, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    if !metadata.isEmpty {
                        Text(metadata).font(.callout.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    if film.isEpisode && !detail {
                        Text(film.subtitle).font(.headline).lineLimit(1)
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
                        }
                        let saved = library.shelves[.jellyfin]?.savedTitles?.contains(title.itemID) == true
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
                        .accessibilityIdentifier(detail ? "title.watchlist" : "featured.watchlist")
                    }
                    Spacer()
                    pages()
                }.buttonStyle(.glass).controlSize(.large).focusSection()
            }
            .defaultFocus($playFocused, true)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, minHeight: 590, alignment: .bottomLeading)
            .background {
                LibraryImage(
                    keys: images ?? ArtworkKey.images(for: film, cinematic: true), seed: film.titleItemID,
                    fitBackdrop: true
                )
                .id(film.id).transition(.opacity)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.78), location: 0),
                            .init(color: .black.opacity(0.44), location: 0.41),
                            .init(color: .clear, location: 0.64),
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
