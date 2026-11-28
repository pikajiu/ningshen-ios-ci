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
    @State private var sway = 0.0

    private static let angles: [[Double]] = [
        [-40], [-42, 42], [-66, -34, 50], [-64, -30, 30, 64], [-72, -46, -22, 30, 62],
        [-72, -48, -24, 24, 48, 72], [-74, -56, -38, -20, 26, 50, 72],
        [-74, -56, -38, -20, 20, 38, 56, 74], [-76, -61, -46, -31, -17, 22, 40, 58, 76]
    ]
    private static let tailLines = [
        "snow": 0xC9B9A2, "moon": 0xAEB8B5, "ash": 0xA3978A, "autumn": 0xC29A63,
        "apricot": 0xD9A897, "dai": 0x8D9EA6, "maple": 0xB4693A, "jade": 0x1F1B18
    ]

    private var count: Int { min(9, max(1, tails)) }
    private var eyeColor: String { coat == "jade" ? "light" : "dark" }

    var animatableData: Double {
        get { growthProgress }
        set { growthProgress = newValue }
    }

    private var tailFan: (angles: [Double], width: CGFloat, length: CGFloat, newTail: Int?, opacity: Double, glow: Double) {
        let target = Self.angles[count - 1]
        let widths: [CGFloat] = [15, 15, 13.5, 13.5, 12, 12, 10.5, 10.5, 10.5]
        let length: CGFloat = count <= 5 ? 47 : 42
        let progress = min(1, max(0, growthProgress))
        guard let oldCount = growingFrom, oldCount > 0, oldCount == count - 1, progress < 1 else {
            if let oldCount = growingFrom, oldCount > 0, oldCount < count - 1, progress < 1 {
                // An imported total can cross several thresholds in one settlement.
                return (Self.angles[oldCount - 1], widths[oldCount - 1], oldCount <= 5 ? 47 : 42, nil, 1, 0)
            }
            return (target, widths[count - 1], length, nil, 1, count == 9 ? 1 : 0)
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
        let oldWidth = widths[oldCount - 1]
        let oldLength: CGFloat = oldCount <= 5 ? 47 : 42
        let glow = count == 9 ? max(0, progress * 2 - 1) : 0
        return (angles, oldWidth + (widths[count - 1] - oldWidth) * CGFloat(eased),
                oldLength + (length - oldLength) * CGFloat(eased), insertion, 1 - pow(1 - min(1, progress / 0.7), 3), glow)
    }

    var body: some View {
        let fan = tailFan
        ZStack {
            Canvas { context, size in
                var drawing = context
                drawing.scaleBy(x: size.width / 224, y: size.height / 224)
                drawing.translateBy(x: 112, y: 180)
                let tone = DecorItem.catalog.first { $0.category == .coat && $0.key == coat }?.swatch ?? 0xEEE4D4
                if fan.glow > 0 {
                    drawing.fill(Path(ellipseIn: CGRect(x: -92, y: -148, width: 184, height: 184)),
                                 with: .color(Ink.gold.opacity(0.14 * fan.glow)))
                    drawing.fill(Path(ellipseIn: CGRect(x: -70, y: -126, width: 140, height: 140)),
                                 with: .color(Ink.gold.opacity(0.10 * fan.glow)))
                }
                for (index, angle) in fan.angles.enumerated() {
                    let rx = fan.width
                    let ry = fan.length
                    var rotated = drawing
                    rotated.rotate(by: .degrees(angle))
                    if index == fan.newTail { rotated.opacity = fan.opacity }
                    let tail = Path(ellipseIn: CGRect(x: -rx, y: -2 - 2 * ry, width: 2 * rx, height: 2 * ry))
                    rotated.fill(tail, with: .color(Ink.color(tone)))
                    rotated.stroke(tail, with: .color(Ink.color(Self.tailLines[coat] ?? 0xC9B9A2)), lineWidth: 1.3)
                }
            }
            .opacity(dimmed ? 0.45 : 1)
            .rotationEffect(.degrees(sway), anchor: UnitPoint(x: 0.5, y: 180 / 224))
            if cushion != "none" { layer("Cushion-" + cushion) }
            if ornament != "none" { layer("Ornament-" + ornament) }
            layer("FoxBody-" + coat)
            Canvas { context, size in
                var drawing = context
                drawing.scaleBy(x: size.width / 224, y: size.height / 224)
                drawing.translateBy(x: 12, y: 12)
                var mark = Path()
                mark.move(to: CGPoint(x: 100, y: 78.5))
                mark.addQuadCurve(to: CGPoint(x: 100, y: 88), control: CGPoint(x: 102.6, y: 83))
                mark.addQuadCurve(to: CGPoint(x: 100, y: 78.5), control: CGPoint(x: 97.4, y: 83))
                drawing.fill(mark, with: .color(Ink.color(count == 9 ? 0xB08F55 : 0xC2462B)))
            }
            layer("FoxClosed-" + eyeColor).opacity(eyesOpen ? 0 : 1)
            layer("FoxOpen-" + eyeColor).opacity(eyesOpen ? 1 : 0)
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: eyesOpen)
        .onAppear {
            if breathing && !reduceMotion {
                sway = -1.6
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { sway = 1.6 }
            }
        }
        .accessibilityLabel("阿凝，\(PracticeRules.names[count - 1])，\(eyesOpen ? "睁着眼" : "闭眼静坐")")
    }

    private func layer(_ name: String) -> some View {
        Image(name).resizable().accessibilityHidden(true)
    }
}
