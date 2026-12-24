import SwiftUI
import UIKit
import XCTest
@testable import NingShen

/// Locks the text contrast of the palette tokens used as text colors (WCAG AA, 4.5:1).
final class AccessibilityPaletteTests: XCTestCase {
    private func components(_ color: Color, _ style: UIUserInterfaceStyle) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    private func luminance(_ color: Color, _ style: UIUserInterfaceStyle) -> CGFloat {
        let c = components(color, style)
        func channel(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    private func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> CGFloat {
        let la = luminance(a, style), lb = luminance(b, style)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    func testGoldTextMeetsWCAGAAOnEverySurface() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for surface in [Ink.paper, Ink.card, Ink.soft] {
                XCTAssertGreaterThanOrEqual(contrast(Ink.gold, surface, style), 4.5,
                                            "gold contrast \(contrast(Ink.gold, surface, style)) in \(style.rawValue)")
            }
        }
    }

    func testMonthCalendarDayTextMeetsWCAGAAInEveryHeatLevel() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for level in 0..<3 {
                XCTAssertGreaterThanOrEqual(contrast(Ink.reportHeat[level], Ink.text, style), 4.5,
                                            "heat level \(level) in \(style.rawValue)")
            }
            for level in 3..<5 {
                XCTAssertGreaterThanOrEqual(contrast(Ink.reportHeat[level], Ink.paper, style), 4.5,
                                            "heat level \(level) in \(style.rawValue)")
            }
        }
    }

    func testControlOutlineMeetsNonTextContrast() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for surface in [Ink.paper, Ink.card, Ink.soft] {
                let ratio = contrast(Ink.controlLine, surface, style)
                XCTAssertGreaterThanOrEqual(ratio, 3,
                                            "controlLine contrast \(ratio) in \(style.rawValue)")
            }
        }
    }
}
