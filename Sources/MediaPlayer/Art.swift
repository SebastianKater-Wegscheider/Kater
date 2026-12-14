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
    @State private var displayed: (request: Request, image: ArtworkStore.Bitmap?)?

    var body: some View {
        let store = library.artwork
        let request = Request(account: library.accounts[.jellyfin]?.id, keys: keys)
        let current = displayed?.request == request
        // Consult memory during layout so recycling a cell never flashes the placeholder.
        let hit = keys.lazy.compactMap { store?.cachedBitmap($0) }.first
        let preview = keys.lazy.compactMap { $0.preview }.compactMap { store?.cachedBitmap($0) }.first
        let image = (current ? displayed?.image : nil) ?? hit ?? preview
        GeometryReader { geo in
            ZStack {
                ArtworkPlaceholder(seed: seed, symbol: (keys.isEmpty || current) && image == nil ? symbol : nil)
                if let image {
                    if fitBackdrop {
                        FittedBackdrop(image: image.image, fill: image.fill).transition(.opacity)
                    } else {
                        Image(decorative: image.image, scale: 1).resizable().scaledToFill().transition(.opacity)
                    }
                }
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .task(id: request) {
            guard let store, !keys.isEmpty else { return }
            if let first = keys.first, let image = store.cachedBitmap(first) {
                displayed = (request, image)
                return
            }
            let image = await store.bitmap(keys)
            guard !Task.isCancelled, store === library.artwork else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { displayed = (request, image) }
        }.accessibilityHidden(true)
    }
}

/// Keep the entire original in view. Only the defocused background fills the
/// stage. Both layers share the one image already decoded by the artwork store.
private struct FittedBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let image: CGImage
    let fill: CGImage?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let aspect = CGFloat(image.width) / CGFloat(image.height)
            let horizontal = size.width > size.height * aspect
            let start: UnitPoint = horizontal ? .leading : .bottom
            let end: UnitPoint = horizontal ? .trailing : .top
            let gap = horizontal
                ? 1 - size.height * aspect / max(1, size.width)
                : 1 - size.width / aspect / max(1, size.height)
            // The image mask is relative to the original, the material to the
            // entire stage. Keep their edges aligned as the window changes size.
            let feather = min(0.30, max(0.001, gap * 1.3))
            let reach = gap + (1 - gap) * feather
            let art = Image(decorative: image, scale: 1).resizable()
            ZStack(alignment: horizontal ? .trailing : .top) {
                if !reduceTransparency, gap > 0, let fill {
                    Image(decorative: fill, scale: 1).resizable().interpolation(.high)
                        .scaledToFill().frame(width: size.width, height: size.height).clipped()
                }
                art.scaledToFit()
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.10), location: feather * 0.2),
                            .init(color: .black.opacity(0.90), location: feather * 0.8),
                            .init(color: .black, location: feather),
                        ], startPoint: start, endPoint: end)
                    }
            }
            .frame(width: size.width, height: size.height, alignment: horizontal ? .trailing : .top)
            .background(.black)
            .overlay {
                if !reduceTransparency {
                    BackdropMaterial(gap: gap, reach: reach, start: start, end: end)
                }
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(contrast == .increased ? 0.86 : 0.56), location: 0),
                    .init(color: .black.opacity(contrast == .increased ? 0.60 : 0.24), location: reach * 0.66),
                    .init(color: .clear, location: reach),
                ], startPoint: start, endPoint: end)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Keep scroll updates local to a single native material. The sharp image,
/// the soft fill, the title and the shelf views don't depend on the offset.
private struct BackdropMaterial: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0
    let gap: CGFloat
    let reach: CGFloat
    let start: UnitPoint
    let end: UnitPoint

    private func opacity(_ base: Double) -> Color {
        .black.opacity(base + (1 - base) * progress * 0.9)
    }

    var body: some View {
        let reduceMotion = reduceMotion
        let edge = min(1, Double(gap) * 60)
        Rectangle().fill(.regularMaterial)
            .mask {
                LinearGradient(stops: [
                    .init(color: opacity(0.82 * edge), location: 0),
                    .init(color: opacity(0.65 * edge), location: gap * 0.8),
                    .init(color: opacity(0.45 * edge), location: gap),
                    .init(color: opacity(0), location: reach),
                    .init(color: opacity(0), location: 1),
                ], startPoint: start, endPoint: end)
            }
            .onGeometryChange(for: Double.self) { proxy in
                guard !reduceMotion else { return 0 }
                let frame = proxy.frame(in: .scrollView(axis: .vertical))
                return CatalogueLayout.blurProgress(top: frame.minY, height: frame.height)
            } action: { progress = $0 }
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
    var pages: HighlightPages?
    @ViewBuilder let art: Art
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric private var height = 265.0
    #if os(tvOS)
        @ScaledMetric(relativeTo: .largeTitle) private var titleHeight = 126.0
    #else
        @ScaledMetric(relativeTo: .largeTitle) private var titleHeight = 82.0
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }

    private var highContrast: Bool { solid || contrast == .increased }

    private var minimumHeight: CGFloat? {
        if largeText { return nil }
        if featured == nil { return compact ? height * 0.70 : height }
        return compact ? height : height * 1.28
    }

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var widthClass
        private var prominent: Bool { widthClass == .regular }
        private var inlinePages: Bool { widthClass == .compact && featured != nil && !largeText }
    #else
        private var prominent: Bool { false }
        private var inlinePages: Bool { false }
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
                // In portrait, faces tend to sit in the first few rows of the image.
                // Keep both capsules together above the title, clear of the top edge.
                if inlinePages { Spacer(minLength: 68) }
                HStack(spacing: 6) {
                    let badge = Label(
                        LocalizedStringKey(featured.hasProgress ? "Continue Watching" : featured.isEpisode ? "Up Next" : "Featured"),
                        systemImage: featured.hasProgress ? "play.circle.fill" : "sparkles.tv")
                    ViewThatFits(in: .horizontal) {
                        badge.fixedSize()
                        badge.labelStyle(.iconOnly)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.62), in: Capsule())
                    if inlinePages, let pages {
                        Spacer(minLength: 0)
                        pages
                    }
                }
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
            if !largeText && !inlinePages { Spacer(minLength: featured != nil ? 0 : compact ? 12 : 40) }
            HeroTitle(text: title)
                .frame(height: largeText || featured == nil ? nil : titleHeight * (compact ? 0.8 : 1),
                    alignment: .bottomLeading)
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
                    if !inlinePages, let pages {
                        // A longer Resume label must not move the paging buttons.
                        pages.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }.lineLimit(1)
            }
        }.padding(largeText ? 16 : compact ? 18 : 24)
            .frame(
                maxWidth: .infinity, minHeight: minimumHeight, alignment: .leading
            )
            .foregroundStyle(.white)
            .background {
                art.overlay {
                    GeometryReader { geo in
                        // Ease off the bottom shade as space opens up beside the title.
                        let ratio = Double(geo.size.width / max(1, geo.size.height))
                        let wide = featured == nil || largeText ? 0.0 : min(1, max(0, (ratio - 2.2) / 1.3))
                        LinearGradient(
                            colors: [
                                .black.opacity(highContrast || largeText ? 0.62 : 0.12),
                                .black.opacity(highContrast ? 0.83 : 0.54 - 0.32 * wide),
                                .black.opacity(highContrast ? 1 : 0.88 - 0.34 * wide),
                            ],
                            startPoint: .top, endPoint: .bottom)
                    }
                }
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
