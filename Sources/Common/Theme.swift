import SwiftUI
import UIKit

/// Design tokens for the whole app. One place to tune look & feel.
enum Theme {
    // MARK: Spacing (4 / 8 rhythm)
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // MARK: Corner radius
    enum Radius {
        static let sm: CGFloat = 10
        static let md: CGFloat = 14
        static let lg: CGFloat = 20
        static let pill: CGFloat = 999
    }

    // MARK: Motion — short, spatial, context-aware
    enum Motion {
        /// Quick UI state changes (toggles, chips, badges).
        static let quick: Animation = .easeOut(duration: 0.18)
        /// Content appearing / cards / list changes.
        static let standard: Animation = .spring(response: 0.36, dampingFraction: 0.86)
        /// Larger transitions (navigation-adjacent, sheets).
        static let emphasized: Animation = .spring(response: 0.5, dampingFraction: 0.82)
    }
}

// MARK: - Semantic colors (system-driven, adapt to light/dark/contrast automatically)

extension Color {
    /// Screen background.
    static let appGroupedBackground = Color(uiColor: .systemGroupedBackground)
    /// Elevated surface (cards, tiles).
    static let appSurface = Color(uiColor: .secondarySystemGroupedBackground)
    /// Surface nested inside a card.
    static let appSurfaceRaised = Color(uiColor: .tertiarySystemGroupedBackground)
    /// Hairline borders / dividers.
    static let appHairline = Color(uiColor: .separator)
    /// Subtle fill for chips / progress tracks.
    static let appFill = Color(uiColor: .tertiarySystemFill)

    // Dark in the light theme, bright in the dark one, so each works both as text on
    // a card and as a fill under `onStrongFill` (contrast ≥ 4.5; ReadabilityTests).
    static let positive = dynamic(light: (0.05, 0.46, 0.21), dark: (0.20, 0.80, 0.44))
    static let negative = dynamic(light: (0.76, 0.11, 0.11), dark: (0.99, 0.54, 0.54))
    static let warning = dynamic(light: (0.64, 0.31, 0.00), dark: (0.96, 0.62, 0.07))
    static let info = dynamic(light: (0.10, 0.37, 0.80), dark: (0.42, 0.69, 1.00))

    /// Text and icons on a solid status colour or the accent.
    static let onStrongFill = dynamic(light: (1, 1, 1), dark: (0.07, 0.07, 0.08))

    fileprivate static func dynamic(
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

// MARK: - Grade colour scale (1 red → 6 green)

private let gradeThree = Color.dynamic(light: (0.51, 0.39, 0.00), dark: (0.92, 0.78, 0.20))
private let gradeFour = Color.dynamic(light: (0.05, 0.45, 0.42), dark: (0.40, 0.78, 0.60))
/// "np", "bz", a lone plus — marks without a value.
private let gradeWithoutValue = Color.dynamic(light: (0.38, 0.38, 0.41), dark: (0.68, 0.68, 0.71))

func gradeColor(for value: Double?) -> Color {
    guard let value else { return gradeWithoutValue }
    switch value {
    case ..<1.75: return .negative
    case ..<2.75: return .warning
    case ..<3.75: return gradeThree
    case ..<4.75: return gradeFour
    default: return .positive
    }
}

func attendanceColor(_ kind: AttendanceKind) -> Color {
    switch kind {
    case .present, .presentCustom: return .positive
    case .absent: return .negative
    // Settled: nothing left for a parent to do about it.
    case .absentExcused: return .quiet
    case .belated: return .info
    case .released: return .info
    }
}

func attendanceIcon(_ kind: AttendanceKind) -> String {
    switch kind {
    case .present, .presentCustom: return "checkmark"
    case .absent: return "xmark"
    case .absentExcused: return "checkmark.shield"
    case .belated: return "clock"
    case .released: return "figure.walk.departure"
    }
}

// MARK: - Elevation

extension View {
    /// Soft, iOS-appropriate card shadow (barely-there depth).
    func cardShadow(_ strong: Bool = false) -> some View {
        shadow(color: .black.opacity(strong ? 0.10 : 0.05),
               radius: strong ? 14 : 6, x: 0, y: strong ? 6 : 2)
    }
}

// MARK: - Liquid Glass (iOS 26) with pre-26 fallbacks
//
// Deployment target is still iOS 17, so every glass API lives behind an
// availability check with the closest older equivalent as the fallback. Glass is
// for floating controls and overlays — content surfaces (Card, StatTile) stay
// opaque on purpose.

extension View {
    /// The screen's primary action. Glass on iOS 26, bordered-prominent before it.
    @ViewBuilder func primaryActionStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// A secondary floating control (week chevrons, toolbar actions). Pre-26 the
    /// view is left exactly as it was — the old look is the intended fallback.
    @ViewBuilder func glassControlStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            self
        }
    }

    /// Floating panel over content — progress overlays and the like.
    @ViewBuilder func glassPanel(cornerRadius: CGFloat = Theme.Radius.md) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    /// Lets the tab bar shrink out of the way while reading long lists (iOS 26).
    @ViewBuilder func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
}
