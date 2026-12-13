import MediaCore
import SwiftUI

/// Original, resolution-independent fallback when a server has no artwork.
struct Landscape: View {
    var live = false
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let tint =
                live
                ? [
                    Color(red: 0.02, green: 0.18, blue: 0.26), Color(red: 0.17, green: 0.64, blue: 0.64),
                    Color(red: 0.85, green: 0.88, blue: 0.61),
                ]
                : [
                    Color(red: 0.29, green: 0.34, blue: 0.60), Color(red: 0.92, green: 0.52, blue: 0.47),
                    Color(red: 1, green: 0.75, blue: 0.41),
                ]
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: tint), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.68)))
            let r = min(h * 0.15, w * 0.12)
            context.fill(
                Path(ellipseIn: CGRect(x: w * 0.75 - r, y: h * 0.40 - r, width: r * 2, height: r * 2)),
                with: .color(Color(red: 1, green: 0.91, blue: 0.68)))
            func ridge(_ coordinates: [(CGFloat, CGFloat)], _ color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for (x, y) in coordinates { path.addLine(to: CGPoint(x: x * w, y: y * h)) }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge(
                [
                    (0, 0.42), (0.14, 0.31), (0.32, 0.54), (0.46, 0.37), (0.56, 0.5), (0.61, 0.43), (0.8, 0.62),
                    (1, 0.25),
                ],
                live ? .init(red: 0.09, green: 0.41, blue: 0.44) : .init(red: 0.70, green: 0.37, blue: 0.39))
            ridge(
                [(0, 0.35), (0.12, 0.52), (0.24, 0.44), (0.44, 0.67), (0.63, 0.61), (0.75, 0.7), (1, 0.41)],
                live ? .init(red: 0.06, green: 0.29, blue: 0.36) : .init(red: 0.43, green: 0.26, blue: 0.37))
            ridge([(0, 0.72), (1, 0.72)], tint[2].opacity(0.82))
            ridge(
                [(0, 0.5), (0.17, 0.71), (0.56, 0.8), (0.4, 0.86), (0.86, 1), (1, 1)],
                Color(red: 0.11, green: 0.14, blue: 0.24))
            ridge(
                [(0, 1), (0.69, 1), (0.77, 0.87), (0.68, 0.8), (0.83, 0.71), (1, 0.52)],
                live ? .init(red: 0.04, green: 0.18, blue: 0.21) : .init(red: 0.20, green: 0.18, blue: 0.28))
            if !live {
                // A cable car in the same position as the FigCraft landscape.
                let cable = Color(red: 0.14, green: 0.14, blue: 0.22)
                let x = w * 0.285
                let y = h * 0.184
                let unit = min(h, w * 0.75)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 0.06 * h))
                path.addQuadCurve(to: CGPoint(x: w, y: 0.38 * h), control: CGPoint(x: 0.5 * w, y: 0.3 * h))
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + unit * 0.065))
                context.stroke(path, with: .color(cable), lineWidth: max(1, unit * 0.005))
                let body = CGRect(x: x - unit * 0.054, y: y + unit * 0.05, width: unit * 0.108, height: unit * 0.102)
                context.fill(Path(roundedRect: body, cornerRadius: unit * 0.017), with: .color(cable))
                for i in 0..<3 {
                    let pane = CGRect(
                        x: x + unit * (-0.043 + CGFloat(i) * 0.031), y: y + unit * 0.065,
                        width: unit * 0.024, height: unit * 0.04)
                    context.fill(Path(pane), with: .color(tint[2]))
                }
                let stripe = CGRect(x: x - unit * 0.05, y: y + unit * 0.112, width: unit * 0.10, height: unit * 0.015)
                context.fill(Path(stripe), with: .color(.orange))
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
            imageID: still || cinematic ? film.stillID ?? film.imageID : film.imageID,
            backdropID: cinematic ? film.backdropID ?? film.seriesID : nil,
            width: cinematic ? 1280 : 640)
    }
}

struct LibraryImage: View {
    @Environment(Library.self) private var library
    let imageID: String?
    var backdropID: String?
    var width = 640
    @State private var bytes: Data?

    var body: some View {
        GeometryReader { geo in
            Group {
                #if os(macOS)
                    if let bytes, let image = NSImage(data: bytes) {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Landscape()
                    }
                #else
                    if let bytes, let image = UIImage(data: bytes) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Landscape()
                    }
                #endif
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }.task(id: [library.accounts[.jellyfin]?.id.uuidString, backdropID, imageID]) {
            bytes = nil
            guard let account = library.accounts[.jellyfin] else { return }
            let client = Jellyfin(account)
            if let backdropID, let data = try? await client.image(backdropID, backdrop: true, width: 1440) {
                if !Task.isCancelled { bytes = data }
                return
            }
            guard !Task.isCancelled, let imageID else { return }
            let data = try? await client.image(imageID, width: width)
            if !Task.isCancelled { bytes = data }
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
                .font(.subheadline.weight(.semibold))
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
            if !largeText { Spacer(minLength: compact ? 12 : 40) }
            Text(title).font(largeText ? .headline : .largeTitle.bold())
                .lineLimit(largeText ? nil : 3)
                .accessibilityAddTraits(.isHeader)
            if largeText {
                // Keep the main action near the top even at the largest text size.
                playAction.buttonStyle(.plain)
                Text(detail).font(.subheadline)
                detailsLink
            } else {
                Text(detail).font(.headline).lineLimit(3)
                HStack(spacing: 12) {
                    if highContrast || prominent || featured != nil {
                        playAction.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                    } else {
                        playAction.buttonStyle(.glass)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                    detailsLink
                }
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
