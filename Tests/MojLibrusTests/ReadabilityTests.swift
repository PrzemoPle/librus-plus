import SwiftUI
import XCTest
@testable import MojLibrus

/// Grades are read at a glance, in the sun, on a small screen: colours keep the
/// WCAG AA contrast and numbers look the way they do in a Polish school.
final class ReadabilityTests: XCTestCase {
    private typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat)

    /// Sheets (the simulator, lesson details) sit on a lighter dark than the tabs do.
    private let themes: [(String, UIUserInterfaceStyle, UIUserInterfaceLevel)] = [
        ("jasny", .light, .base), ("ciemny", .dark, .base), ("ciemny arkusz", .dark, .elevated),
    ]

    private func traits(_ style: UIUserInterfaceStyle, _ level: UIUserInterfaceLevel,
                        _ contrast: UIAccessibilityContrast = .normal) -> UITraitCollection {
        UITraitCollection {
            $0.userInterfaceStyle = style
            $0.userInterfaceLevel = level
            $0.accessibilityContrast = contrast
        }
    }

    private func rgb(_ color: Color, _ traits: UITraitCollection) -> RGB {
        var c: RGB = (0, 0, 0)
        var alpha: CGFloat = 0
        UIColor(color).resolvedColor(with: traits).getRed(&c.r, green: &c.g, blue: &c.b, alpha: &alpha)
        return c
    }

    private func mix(_ top: RGB, _ share: CGFloat, over base: RGB) -> RGB {
        (top.r * share + base.r * (1 - share), top.g * share + base.g * (1 - share), top.b * share + base.b * (1 - share))
    }

    private func contrast(_ a: RGB, _ b: RGB) -> CGFloat {
        func luminance(_ c: RGB) -> CGFloat {
            func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
        }
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    func testGradeAndStatusColoursAreReadable() {
        let colours: [(String, Color)] = [
            ("ocena 1", gradeColor(for: 1)), ("ocena 2", gradeColor(for: 2)), ("ocena 3", gradeColor(for: 3)),
            ("ocena 4", gradeColor(for: 4)), ("ocena 5", gradeColor(for: 5)), ("ocena 6", gradeColor(for: 6)),
            ("bez wartości", gradeColor(for: nil)), ("spóźnienie", attendanceColor(.belated)),
        ]
        for (theme, style, level) in themes {
            let traits = traits(style, level)
            let card = rgb(.appSurface, traits), label = rgb(.onStrongFill, traits)
            for (name, colour) in colours {
                let fill = rgb(colour, traits)
                XCTAssertGreaterThanOrEqual(contrast(label, fill), 4.5, "\(name), \(theme): napis na kolorze")
                XCTAssertGreaterThanOrEqual(contrast(fill, card), 4.5, "\(name), \(theme): kolor na karcie")
                XCTAssertGreaterThanOrEqual(
                    contrast(fill, mix(fill, 0.14, over: card)), 4.5, "\(name), \(theme): kolor na swoim tle")
            }
        }
    }

    func testSupportingTextIsReadable() {
        for (theme, style, level) in themes {
            let traits = traits(style, level)
            let card = rgb(.appSurface, traits), label = rgb(.quiet, traits)
            // The grey behind the cards: section headings, footers, "Zsynchronizowano…".
            let screen: RGB = style == .light ? (0.949, 0.949, 0.969) : (level == .base ? (0, 0, 0) : (0.110, 0.110, 0.118))
            XCTAssertGreaterThanOrEqual(contrast(label, card), 4.5, "\(theme): na karcie")
            XCTAssertGreaterThanOrEqual(contrast(label, screen), 4.5, "\(theme): na tle ekranu")
            // More contrast asked for in the system settings is more contrast here.
            let stronger = rgb(.quiet, self.traits(style, level, .high))
            XCTAssertGreaterThanOrEqual(contrast(stronger, card), 7, "\(theme): zwiększony kontrast")
        }
    }

    func testAnExcusedAbsenceIsNotAWarning() {
        XCTAssertEqual(attendanceColor(.absentExcused), .quiet)
        XCTAssertNotEqual(attendanceColor(.absent), .quiet)
    }

    func testNumbersUseADecimalComma() {
        XCTAssertEqual(GradeMath.format(3.567), "3,57")
        XCTAssertEqual(GradeMath.format(4), "4,00")
        XCTAssertEqual(GradeMath.formatDelta(0.25), "+0,25")
        XCTAssertEqual(GradeMath.formatShort(5), "5")
        XCTAssertEqual(GradeMath.formatShort(2.5), "2,5")
    }

    func testRoomIsNotCalledARoomTwice() {
        XCTAssertEqual(RoomLabel.text("12"), "sala 12")
        XCTAssertEqual(RoomLabel.text("sala gimn."), "sala gimn.")
        XCTAssertEqual(RoomLabel.text("Mała sala"), "Mała sala")
    }
}
