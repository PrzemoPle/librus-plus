import SwiftUI
import UIKit

// Colours of statuses and supporting text, the same in the app and in the widgets.

extension Color {
    // Dark in the light theme, bright in the dark one, so each works both as text on
    // a card and as a fill under `onStrongFill` (contrast ≥ 4.5; ReadabilityTests).
    static let positive = dynamic(light: (0.05, 0.46, 0.21), dark: (0.20, 0.80, 0.44))
    static let negative = dynamic(light: (0.76, 0.11, 0.11), dark: (0.99, 0.54, 0.54))
    static let warning = dynamic(light: (0.64, 0.31, 0.00), dark: (0.96, 0.62, 0.07))
    static let info = dynamic(light: (0.10, 0.37, 0.80), dark: (0.42, 0.69, 1.00))

    /// The app's AccentColor, for the widgets: they have no asset catalogue.
    static let brand = dynamic(light: (0.043, 0.505, 0.545), dark: (0.157, 0.612, 0.639))

    /// Text and icons on a solid status colour or the accent.
    static let onStrongFill = dynamic(light: (1, 1, 1), dark: (0.07, 0.07, 0.08))

    static func dynamic(
        light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(uiColor: UIColor {
            let c = $0.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

extension ShapeStyle where Self == Color {
    /// Supporting text: dates, teachers, rooms, captions. The system's `.secondary` has
    /// a contrast of only 3.4 in the light theme, too little for small type.
    static var quiet: Color { quietGrey }
}

private let quietGrey = Color(uiColor: UIColor { traits in
    // Follows "Increase Contrast", as the system greys do.
    let isStrong = traits.accessibilityContrast == .high
    let level: CGFloat = traits.userInterfaceStyle == .dark ? (isStrong ? 0.82 : 0.66) : (isStrong ? 0.27 : 0.40)
    return UIColor(red: level, green: level, blue: level + 0.03, alpha: 1)
})
