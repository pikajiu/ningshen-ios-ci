import SwiftUI

struct AningFox: View, Animatable {
    var tails = 1
    var coat = "snow"
    var cushion = "plain"
    var ornament = "none"
    var eyesOpen = false
    var dimmed = false
    var breathing = false
    var growingFrom: Int? = nil
    var growthProgress = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct TailPalette {
        let root: Int
        let mid: Int
        let tip: Int
        let aura: Int
    }

    private static let angles: [[Double]] = [
        [-42],
        [-46, 46],
        [-58, 0, 58],
        [-68, -26, 26, 68],
        [-74, -38, 0, 38, 74],
        [-78, -48, -18, 18, 48, 78],
        [-82, -56, -28, 0, 28, 56, 82],
        [-84, -60, -36, -13, 13, 36, 60, 84],
        [-84, -63, -42, -21, 0, 21, 42, 63, 84]
    ]

    private static let knownBodies: Set<String> = [
        "snow", "wisteria", "moon", "ash", "autumn", "apricot", "dai", "maple", "jade"
    ]

    private static let palettes: [String: TailPalette] = [
        "snow":     .init(root: 0xD8CEBE, mid: 0xEAE3D7, tip: 0xFAF7F2, aura: 0xD8CEBE),
        "wisteria": .init(root: 0x9A7EC0, mid: 0xC4B0DF, tip: 0xF4EFFA, aura: 0xB996E6),
        "moon":     .init(root: 0x7FA68A, mid: 0xB3CEBA, tip: 0xEFF6F1, aura: 0x9AC4A6),
        "ash":      .init(root: 0x9BA3AA, mid: 0xC5CBD0, tip: 0xF1F3F5, aura: 0xB4BCC4),
        "autumn":   .init(root: 0xC7964A, mid: 0xE5C487, tip: 0xFBF4E4, aura: 0xDFB86B),
        "apricot":  .init(root: 0xCE8688, mid: 0xE8B6B4, tip: 0xFBF0EE, aura: 0xE6A6A8),
        "dai":      .init(root: 0x6E999E, mid: 0xA8C6C8, tip: 0xEFF6F6, aura: 0x8EBAC0),
        "maple":    .init(root: 0xBD6442, mid: 0xDF9B78, tip: 0xFBF0E9, aura: 0xD98B66),
        "jade":     .init(root: 0x4A4E58, mid: 0x8E939E, tip: 0xECEDF0, aura: 0x7A808E)
    ]

    private var count: Int { min(9, max(1, tails)) }
    private var bodyAssetName: String {
        Self.knownBodies.contains(coat) ? "FoxBody-" + coat : "FoxBody-snow"
    }

    var animatableData: Double {
        get { growthProgress }
        set { growthProgress = newValue }
    }

    private var tailFan: (angles: [Double], scale: CGFloat, newTail: Int?, opacity: Double, glow: Double) {
        let target = Self.angles[count - 1]
        let targetScale: CGFloat = count <= 4 ? 1.0 : count <= 6 ? 0.97 : 0.94
        let progress = min(1, max(0, growthProgress))
        guard let oldCount = growingFrom, oldCount > 0, oldCount == count - 1, progress < 1 else {
            if let oldCount = growingFrom, oldCount > 0, oldCount < count - 1, progress < 1 {
                // An imported total can cross several thresholds in one settlement.
                let oldScale: CGFloat = oldCount <= 4 ? 1.0 : oldCount <= 6 ? 0.97 : 0.94
                return (Self.angles[oldCount - 1], oldScale, nil, 1, 0)
            }
            return (target, targetScale, nil, 1, count == 9 ? 1 : 0)
        }

        let old = Self.angles[oldCount - 1]
        let insertion = target.indices.min { left, right in
            func cost(_ index: Int) -> Double {
                old.indices.reduce(0) { sum, source in
                    sum + abs(old[source] - target[source < index ? source : source + 1])
                }
            }
            return cost(left) < cost(right)
        } ?? 0
        let eased = 1 - pow(1 - progress, 3)
        let angles = target.indices.map { index in
            let angle: Double
            if index == insertion {
                angle = (old[max(0, index - 1)] + old[min(old.count - 1, index)]) / 2
            } else {
                angle = old[index < insertion ? index : index - 1]
            }
            return angle + (target[index] - angle) * eased
        }
        let oldScale: CGFloat = oldCount <= 4 ? 1.0 : oldCount <= 6 ? 0.97 : 0.94
        let glow = count == 9 ? max(0, progress * 2 - 1) : 0
        return (
            angles,
            oldScale + (targetScale - oldScale) * CGFloat(eased),
            insertion,
            1 - pow(1 - min(1, progress / 0.7), 3),
            glow
        )
    }

    var body: some View {
        let fan = tailFan
        let palette = Self.palettes[coat] ?? Self.palettes["snow"]!
        let animateTails = breathing && !reduceMotion

        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animateTails)) { timeline in
                let sec = animateTails ? timeline.date.timeIntervalSinceReferenceDate : 0
                Canvas { context, size in
                    drawTails(in: context, size: size, fan: fan, palette: palette, sec: sec, animated: animateTails)
                }
            }
            .opacity(dimmed ? 0.45 : 1)

            if cushion != "none" { layer("Cushion-" + cushion) }
            if ornament != "none" { layer("Ornament-" + ornament) }
            layer(bodyAssetName)
            Canvas { context, size in
                drawHuadian(in: context, size: size)
            }
            layer("FoxClosed-dark").opacity(eyesOpen ? 0 : 1)
            layer("FoxOpen-dark").opacity(eyesOpen ? 1 : 0)
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: eyesOpen)
        .accessibilityLabel("阿凝，\(PracticeRules.names[count - 1])，\(eyesOpen ? "睁着眼" : "闭眼静坐")")
    }

    private func drawTails(
        in context: GraphicsContext,
        size: CGSize,
        fan: (angles: [Double], scale: CGFloat, newTail: Int?, opacity: Double, glow: Double),
        palette: TailPalette,
        sec: Double,
        animated: Bool
    ) {
        var drawing = context
        drawing.scaleBy(x: size.width / 224, y: size.height / 224)

        // Subtle halo behind 9-tail fox
        if fan.glow > 0 {
            let auraCenter = CGPoint(x: 112, y: 114)
            let auraGradient = Gradient(stops: [
                .init(color: Ink.color(palette.aura).opacity(0.20 * fan.glow), location: 0),
                .init(color: Ink.color(palette.aura).opacity(0.06 * fan.glow), location: 0.65),
                .init(color: Ink.color(palette.aura).opacity(0), location: 1)
            ])
            drawing.fill(
                Path(ellipseIn: CGRect(x: 16, y: 18, width: 192, height: 192)),
                with: .radialGradient(auraGradient, center: auraCenter, startRadius: 8, endRadius: 96)
            )
        }

        // Pivot right behind the slender fox's hips (matching 672x672 asset alignment)
        let root = CGPoint(x: 112, y: 161.4)
        let unit: CGFloat = 0.2054 * fan.scale

        // Draw outermost tails first so inner tails overlap naturally
        let orderedIndices = fan.angles.indices.sorted { abs(fan.angles[$0]) > abs(fan.angles[$1]) }
        let gradient = Gradient(stops: [
            .init(color: Ink.color(palette.root), location: 0.0),
            .init(color: Ink.color(palette.mid), location: 0.52),
            .init(color: Ink.color(palette.tip), location: 0.92),
            .init(color: Color.white.opacity(0.95), location: 1.0)
        ])

        for index in orderedIndices {
            let baseAngle = fan.angles[index]
            let dist = abs(baseAngle) / 84.0
            let lengthFactor: CGFloat = 1.05 - CGFloat(dist) * 0.11

            // "极静入定" soft Bezier spine bending with subtle tip phase-lag
            var rootSway = 0.0
            var midBend: CGFloat = 0
            var tipBend: CGFloat = 0
            var stretch: CGFloat = 0
            if animated {
                let omega = 0.85
                let lag = dist * 0.42
                let breath = sin(sec * omega - lag)
                let tipLag = sin(sec * omega - lag - 0.90)
                let sign = baseAngle == 0 ? 0.0 : (baseAngle > 0 ? 1.0 : -1.0)
                rootSway = sign * breath * 0.85
                midBend = CGFloat(breath * 6.5)
                tipBend = CGFloat(tipLag * 14.5)
                stretch = CGFloat(-breath * 4.0)
            }

            var rotated = drawing
            rotated.translateBy(x: root.x, y: root.y)
            rotated.rotate(by: .degrees(baseAngle + rootSway))
            let mirror: CGFloat = baseAngle < 0 ? -1 : 1
            rotated.scaleBy(x: unit * mirror * lengthFactor, y: unit * lengthFactor)
            if index == fan.newTail { rotated.opacity = fan.opacity }

            let path = Self.silkyTailPath(midBend: midBend, tipBend: tipBend, stretch: stretch)
            rotated.fill(
                path,
                with: .linearGradient(
                    gradient,
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 34, y: -610)
                )
            )
            rotated.stroke(path, with: .color(Color.white.opacity(0.55)), lineWidth: 2.2)
        }
    }

    private static func silkyTailPath(midBend m: CGFloat, tipBend k: CGFloat, stretch dy: CGFloat) -> Path {
        // Local coordinates relative to tail root (512, 742) in 1024-unit master space
        var path = Path()
        path.move(to: .zero)
        path.addCurve(
            to: CGPoint(x: -58 + m * 0.95 + k * 0.35, y: -448 + dy * 0.85),
            control1: CGPoint(x: -92 + m * 0.28, y: -116 + dy * 0.2),
            control2: CGPoint(x: -112 + m * 0.85, y: -292 + dy * 0.6)
        )
        path.addCurve(
            to: CGPoint(x: 38 + m * 0.35 + k * 1.35, y: -612 + dy),
            control1: CGPoint(x: -34 + m * 0.75 + k * 0.72, y: -518 + dy * 0.95),
            control2: CGPoint(x: -6 + m * 0.45 + k * 0.95, y: -566 + dy)
        )
        path.addCurve(
            to: CGPoint(x: 80 + m * 0.75, y: -342 + dy * 0.62),
            control1: CGPoint(x: 18 + m * 0.45 + k * 0.85, y: -528 + dy * 0.92),
            control2: CGPoint(x: 60 + m * 0.90 + k * 0.32, y: -452 + dy * 0.82)
        )
        path.addCurve(
            to: .zero,
            control1: CGPoint(x: 100 + m * 0.35, y: -228 + dy * 0.3),
            control2: CGPoint(x: 73 + m * 0.12, y: -88 + dy * 0.1)
        )
        path.closeSubpath()
        return path
    }

    private func drawHuadian(in context: GraphicsContext, size: CGSize) {
        var drawing = context
        drawing.scaleBy(x: size.width / 224, y: size.height / 224)
        let color = Ink.color(count == 9 ? 0xB08F55 : 0xC2462B)

        // Center lotus petal
        var center = Path()
        center.move(to: CGPoint(x: 112, y: 73.2))
        center.addQuadCurve(to: CGPoint(x: 112, y: 81.2), control: CGPoint(x: 114.2, y: 77.6))
        center.addQuadCurve(to: CGPoint(x: 112, y: 73.2), control: CGPoint(x: 109.8, y: 77.6))
        drawing.fill(center, with: .color(color))

        // Left & right side petals
        var left = Path()
        left.move(to: CGPoint(x: 107.6, y: 76.2))
        left.addQuadCurve(to: CGPoint(x: 110.2, y: 81.0), control: CGPoint(x: 110.0, y: 78.2))
        left.addQuadCurve(to: CGPoint(x: 107.6, y: 76.2), control: CGPoint(x: 107.4, y: 79.4))
        drawing.fill(left, with: .color(color.opacity(0.92)))

        var right = Path()
        right.move(to: CGPoint(x: 116.4, y: 76.2))
        right.addQuadCurve(to: CGPoint(x: 113.8, y: 81.0), control: CGPoint(x: 114.0, y: 78.2))
        right.addQuadCurve(to: CGPoint(x: 116.4, y: 76.2), control: CGPoint(x: 116.6, y: 79.4))
        drawing.fill(right, with: .color(color.opacity(0.92)))
    }

    private func layer(_ name: String) -> some View {
        Image(name).resizable().accessibilityHidden(true)
    }
}
