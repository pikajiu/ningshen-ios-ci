import SwiftUI

/// Dynamic Type-aware replacement for `.font(.system(size:weight:))`.
///
/// The app uses several bespoke display sizes that do not have a one-to-one
/// semantic text style. `@ScaledMetric` keeps the default-size look while
/// letting the size follow the user's Larger Text setting, using the text
/// style the number is closest to as the scaling reference.
struct ScaledFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight

    init(size: CGFloat, weight: Font.Weight, relativeTo textStyle: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight))
    }
}

extension View {
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular,
                    relativeTo textStyle: Font.TextStyle = .body) -> some View {
        modifier(ScaledFontModifier(size: size, weight: weight, relativeTo: textStyle))
    }
}
