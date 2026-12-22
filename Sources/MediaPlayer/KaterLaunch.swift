import SwiftUI

struct KaterLaunch: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ready: Bool
    @State private var finished: Bool
    @State private var elapsed = 0.0

    init(ready: Bool) {
        self.ready = ready
        // A new window on an already restored session opens directly into the app.
        _finished = State(initialValue: ready)
    }

    #if os(tvOS)
        private let side: CGFloat = 288
    #elseif os(macOS)
        private let side: CGFloat = 176
    #else
        private let side: CGFloat = 160
    #endif

    var body: some View {
        let visible = !ready || (!finished && !reduceMotion)
        ZStack {
            if visible {
                Color.black
                    .overlay {
                        artwork
                            .foregroundStyle(Color(white: 250 / 255))
                            .frame(width: side, height: side)
                    }
                    .ignoresSafeArea()
                    #if KATER_IOS15
                        .statusBar(hidden: true)
                    #elseif os(iOS)
                        .statusBarHidden()
                    #endif
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Kater is loading…")
                    #if KATER_IOS15
                    .task(id: reduceMotion) {
                        guard !reduceMotion, !finished else { finished = true; return }
                        withAnimation(.linear(duration: 0.68)) { elapsed = 0.68 }
                        do { try await Task.sleep(nanoseconds: 680_000_000) } catch { return }
                        finished = true
                    }
                    #else
                    .onAppear {
                        guard !reduceMotion, !finished else { finished = true; return }
                        withAnimation(.linear(duration: 0.68)) {
                            elapsed = 0.68
                        } completion: {
                            finished = true
                        }
                    }
                    #endif
            }
        }
        .allowsHitTesting(visible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: visible)
    }

    @ViewBuilder private var artwork: some View {
        if reduceMotion {
            LaunchMark()
        } else if !finished {
            Entrance(elapsed: elapsed)
        } else {
            // Keep the assembled mark still between flicks on longer restores.
            #if KATER_IOS15
            WaitingMark()
            #else
            KeyframeAnimator(initialValue: CGFloat.zero) { flick in
                LaunchMark(flick: flick)
            } keyframes: { _ in
                LinearKeyframe(0, duration: 1.31)
                LinearKeyframe(1, duration: 0.14, timingCurve: .easeInOut)
                LinearKeyframe(-0.22, duration: 0.15, timingCurve: .easeInOut)
                LinearKeyframe(0, duration: 0.21, timingCurve: .easeInOut)
            }
            #endif
        }
    }
}

#if KATER_IOS15
private struct WaitingMark: View {
    @State private var flick: CGFloat = 0

    var body: some View {
        LaunchMark(flick: flick)
            .task {
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 1_310_000_000)
                        withAnimation(.easeInOut(duration: 0.14)) { flick = 1 }
                        try await Task.sleep(nanoseconds: 140_000_000)
                        withAnimation(.easeInOut(duration: 0.15)) { flick = -0.22 }
                        try await Task.sleep(nanoseconds: 150_000_000)
                        withAnimation(.easeInOut(duration: 0.21)) { flick = 0 }
                        try await Task.sleep(nanoseconds: 210_000_000)
                    } catch { return }
                }
            }
    }
}
#endif

/// One clock keeps the staggered entrance in sync even when a frame is skipped.
#if !KATER_IOS15
@Animatable
#endif
private struct Entrance: View {
    var elapsed: Double
    #if KATER_IOS15
    nonisolated var animatableData: Double {
        get { elapsed }
        set { elapsed = newValue }
    }
    #endif

    private func progress(_ start: Double, _ end: Double) -> Double {
        #if KATER_IOS15
        // Evaluate the standard ease-in-out Bézier at the elapsed time.
        let x = min(1, max(0, (elapsed - start) / (end - start)))
        var t = x
        for _ in 0..<4 {
            let time = t * (1.26 + t * (-0.78 + 0.52 * t))
            t -= (time - x) / (1.26 - 1.56 * t + 1.56 * t * t)
        }
        return t * t * (3 - 2 * t)
        #else
        UnitCurve.easeInOut.value(at: min(1, max(0, (elapsed - start) / (end - start))))
        #endif
    }

    private func rise(_ start: Double, _ peak: Double) -> Double {
        1.06 * progress(start, peak) - 0.06 * progress(peak, peak + 0.12)
    }

    var body: some View {
        LaunchMark(left: rise(0.06, 0.32), right: rise(0.15, 0.41), play: rise(0.31, 0.56))
            .scaleEffect(0.68 + 0.32 * progress(0, 0.32))
            .opacity(progress(0, 0.24))
    }
}

#if KATER_IOS15
extension Entrance: Animatable {}
#endif

/// Config/Kater.icon/Assets/Kater.svg in its 1024-point grid. Each ear unfolds
/// from the brow without moving the cheeks or the centre of the play cutout.
private struct LaunchMark: Shape {
    var left: CGFloat = 1
    var right: CGFloat = 1
    var play: CGFloat = 1
    var flick: CGFloat = 0
    #if KATER_IOS15
    var animatableData: CGFloat {
        get { flick }
        set { flick = newValue }
    }
    #endif

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 1024
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + (x - 512) * scale, y: rect.midY + (y - 512) * scale)
        }
        func ear(_ x: CGFloat, _ y: CGFloat, from base: (CGFloat, CGFloat),
                 twitch: (CGFloat, CGFloat) = (0, 0)) -> CGPoint {
            let lift = x < 512 ? left : right
            return point(base.0 + (x - base.0) * lift + twitch.0 * flick,
                         base.1 + (y - base.1) * lift + twitch.1 * flick)
        }

        var path = Path()
        func curve(_ a: CGPoint, _ b: CGPoint, _ end: CGPoint) {
            path.addCurve(to: end, control1: a, control2: b)
        }
        path.move(to: point(512, 832))
        curve(point(306, 832), point(176, 726), point(176, 560))
        curve(point(176, 505), point(200, 468), point(200, 434))
        curve(ear(200, 380, from: (208, 397)), ear(194, 290, from: (236, 361)), ear(207, 224, from: (279, 338)))
        curve(ear(214, 188, from: (311, 321)), ear(230, 174, from: (340, 311)), ear(266, 189, from: (367, 306)))
        curve(ear(318, 210, from: (387, 302)), ear(373, 252, from: (404, 300)), ear(411, 285, from: (418, 299)))
        curve(ear(425, 297, from: (432, 298)), ear(432, 298, from: (440, 297)), point(452, 295))
        curve(point(492, 289), point(532, 289), point(572, 295))
        curve(ear(592, 298, from: (584, 297)), ear(599, 297, from: (592, 298)), ear(613, 285, from: (606, 299)))
        curve(ear(651, 252, from: (620, 300)), ear(706, 210, from: (637, 302), twitch: (41, 20)),
              ear(758, 189, from: (657, 306), twitch: (72, 57)))
        curve(ear(794, 174, from: (684, 311), twitch: (75, 80)), ear(810, 188, from: (713, 321), twitch: (72, 81)),
              ear(817, 224, from: (745, 338), twitch: (53, 79)))
        curve(ear(830, 290, from: (788, 361), twitch: (18, 75)), ear(824, 380, from: (816, 397)), point(824, 434))
        curve(point(824, 468), point(848, 505), point(848, 560))
        curve(point(848, 726), point(718, 832), point(512, 832))
        path.closeSubpath()

        guard play > 0 else { return path }
        let top = point(512 - 120 * play, 554 - 171.426 * play)
        let bottom = point(512 - 120 * play, 554 + 171.426 * play)
        let tip = point(512 + 176.918 * play, 554)
        let radius = 32 * scale * play
        path.move(to: point(512 - 120 * play, 554))
        path.addArc(tangent1End: bottom, tangent2End: tip, radius: radius)
        path.addArc(tangent1End: tip, tangent2End: top, radius: radius)
        path.addArc(tangent1End: top, tangent2End: bottom, radius: radius)
        path.closeSubpath()
        return path
    }
}
