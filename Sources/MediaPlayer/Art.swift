import MediaCore
import SwiftUI

/// A subdued surface is also the permanent treatment for missing artwork.
struct ArtworkPlaceholder: View {
    var seed = ""
    var symbol: String?
    var body: some View {
        let tone = seed.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 13 }
        let hue = 0.53 + Double(tone) * 0.012
        ZStack {
            LinearGradient(
                colors: [
                    Color(hue: hue, saturation: 0.19, brightness: 0.37),
                    Color(hue: hue, saturation: 0.24, brightness: 0.20),
                    Color(hue: hue, saturation: 0.22, brightness: 0.13),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let symbol {
                Image(systemName: symbol).resizable().scaledToFit()
                    .containerRelativeFrame(.horizontal) { width, _ in min(40, width * 0.08) }
                    .frame(maxHeight: 40).foregroundStyle(.white.opacity(0.33))
            }
        }.accessibilityHidden(true)
    }
}

struct Artwork: View {
    let film: Film
    var still = false
    var cinematic = false
    var body: some View {
        LibraryImage(
            keys: ArtworkKey.images(for: film, still: still, cinematic: cinematic),
            seed: film.titleItemID,
            symbol: cinematic ? nil : film.isEpisode ? "tv" : "film")
    }
}

struct LibraryImage: View {
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let keys: [ArtworkKey]
    let seed: String
    var symbol: String?
    var fitBackdrop = false
    private struct Request: Equatable {
        let account: UUID?
        let keys: [ArtworkKey]
    }
    @State private var displayed: (request: Request, image: CGImage?)?

    var body: some View {
        let store = library.artwork
        let request = Request(account: library.accounts[.jellyfin]?.id, keys: keys)
        let current = displayed?.request == request
        // Consult memory during layout so recycling a cell never flashes the placeholder.
        let hit = keys.lazy.compactMap { store?.cached($0) }.first
        let preview = keys.lazy.compactMap { $0.preview }.compactMap { store?.cached($0) }.first
        let image = (current ? displayed?.image : nil) ?? hit ?? preview
        GeometryReader { geo in
            ZStack {
                ArtworkPlaceholder(seed: seed, symbol: (keys.isEmpty || current) && image == nil ? symbol : nil)
                if let image {
                    let artwork = Image(decorative: image, scale: 1).resizable()
                    if fitBackdrop {
                        // Fade the actual image edge, including portrait fallbacks and
                        // ultrawide backdrops. Keep the entire source inside the stage.
                        artwork.scaledToFit()
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .black, location: 0.28),
                                    ], startPoint: .leading, endPoint: .trailing)
                            }
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .trailing)
                            .background(.black).transition(.opacity)
                    } else {
                        artwork.scaledToFill().transition(.opacity)
                    }
                }
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .task(id: request) {
            guard let store, !keys.isEmpty else { return }
            if let first = keys.first, let image = store.cached(first) {
                displayed = (request, image)
                return
            }
            let image = await store.image(keys)
            guard !Task.isCancelled, store === library.artwork else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { displayed = (request, image) }
        }.accessibilityHidden(true)
    }
}

extension Double {
    var timestamp: String {
        guard isFinite, self >= 0, self < 1e10 else { return "0:00" }
        let seconds = Int(self)
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct Hero<Art: View>: View {
    let title: String
    let detail: String
    let actionTitle: String
    let action: () -> Void
    var live = false
    var compact = false
    var featured: Film?
    @ViewBuilder let art: Art
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric private var height = 265.0
    #if os(tvOS)
        @ScaledMetric(relativeTo: .largeTitle) private var wordmarkHeight = 126.0
    #else
        @ScaledMetric(relativeTo: .largeTitle) private var wordmarkHeight = 82.0
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }

    private var highContrast: Bool { solid || contrast == .increased }

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var widthClass
        private var prominent: Bool { widthClass == .regular }
    #else
        private var prominent: Bool { false }
    #endif

    #if os(tvOS)
        @FocusState private var actionFocused: Bool
    #endif

    private var playAction: some View {
        Button(action: action) {
            Group {
                if largeText {
                    Text(actionTitle).font(.callout.bold())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.black)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                } else {
                    Label(actionTitle, systemImage: "play.fill").font(.headline).padding(.horizontal, 8)
                }
            }
            #if os(tvOS)
                .foregroundStyle(highContrast || actionFocused || featured != nil ? .black : .white)
            #else
                .foregroundStyle(highContrast || prominent || featured != nil ? .black : .white)
            #endif
        }
        .controlSize(.large)
        .accessibilityIdentifier("featured.play")
        .accessibilityValue(Text(verbatim: title + ", " + detail))
        #if os(tvOS)
            .focused($actionFocused)
        #endif
    }

    @Environment(Library.self) private var library
    @ViewBuilder private var detailsLink: some View {
        if let featured, let title = library.catalogue.title(for: featured) {
            NavigationLink(value: TitleRoute(id: title.id)) {
                Label("Details", systemImage: "info.circle").labelStyle(.iconOnly)
                    .frame(minWidth: 28, minHeight: 28)
            }.buttonStyle(.glass).controlSize(.large).accessibilityLabel("Details for \(title.name)")
                .accessibilityIdentifier("featured.details")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            if let featured, !largeText {
                Label(
                    featured.hasProgress ? "Continue Watching" : featured.isEpisode ? "Up Next" : "Featured",
                    systemImage: featured.hasProgress ? "play.circle.fill" : "sparkles.tv"
                )
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.62), in: Capsule())
            }
            if live {
                HStack(spacing: 5) {
                    Circle().fill(Color(red: 0.79, green: 0.09, blue: 0.12)).frame(width: 7, height: 7)
                    Text("LIVE").font(.caption.bold()).foregroundStyle(.black)
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(.white, in: Capsule())
                .accessibilityElement(children: .ignore).accessibilityLabel("Live")
            }
            if !largeText { Spacer(minLength: featured != nil ? 0 : compact ? 12 : 40) }
            if let featured {
                // A late logo, a text fallback and a tall wordmark share the same space.
                // Accessibility sizes keep natural text height and never auto-rotate.
                TitleWordmark(film: featured, text: title, highlight: true)
                    .frame(height: largeText ? nil : wordmarkHeight * (compact ? 0.8 : 1), alignment: .bottomLeading)
            } else {
                Text(title).font(largeText ? .headline : .largeTitle.bold())
                    .lineLimit(largeText ? nil : 3).accessibilityAddTraits(.isHeader)
            }
            if largeText {
                // Keep the main action near the top even at the largest text size.
                playAction.buttonStyle(.plain)
                Text(detail).font(.subheadline)
                detailsLink
            } else {
                Text(detail).font(.headline)
                    .lineLimit(featured == nil ? 3 : 2, reservesSpace: featured != nil)
                HStack(spacing: 12) {
                    if highContrast || prominent || featured != nil {
                        playAction.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                    } else {
                        playAction.buttonStyle(.glass)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                    detailsLink
                }.lineLimit(1)
            }
        }.padding(largeText ? 16 : compact ? 18 : 24)
            .frame(
                maxWidth: .infinity, minHeight: largeText ? nil : compact ? height * 0.70 : height, alignment: .leading
            )
            .foregroundStyle(.white)
            .background {
                art.overlay(
                    LinearGradient(
                        colors: [
                            .black.opacity(highContrast || largeText ? 0.62 : 0.12),
                            .black.opacity(highContrast ? 0.83 : 0.54),
                            .black.opacity(highContrast ? 1 : 0.88),
                        ],
                        startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .bottom) {
                if let featured, featured.hasProgress && featured.duration > 0 {
                    ProgressView(value: min(1, featured.position / featured.duration))
                        .progressViewStyle(.linear).tint(.white).accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .environment(\.colorScheme, .dark)
    }
}
