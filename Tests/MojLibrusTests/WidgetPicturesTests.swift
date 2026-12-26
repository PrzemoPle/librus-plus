import SwiftUI
import XCTest
@testable import MojLibrus

/// Draws the widgets with the type sizes of a real iPhone. CI keeps the pictures: it
/// names a folder in `TEST_RUNNER_PICTURES`, which arrives here as `PICTURES`.
@MainActor
final class WidgetPicturesTests: XCTestCase {
    private static let bells = ["08:00-08:45", "08:55-09:40", "09:50-10:35", "10:50-11:35", "11:55-12:40", "12:50-13:35"]

    private func lesson(_ no: Int, _ subject: String, _ room: String) -> WidgetFeed.Lesson {
        let times = Self.bells[no - 1].split(separator: "-").map(String.init)
        return WidgetFeed.Lesson(id: "\(no)", lessonNo: no, start: times[0], end: times[1], subject: subject, room: room)
    }

    private var tuesday: [WidgetFeed.Lesson] {
        var day = [lesson(1, "Matematyka", "12"), lesson(2, "Historia", "8"), lesson(3, "Wychowanie fizyczne", "sala gimn."),
                   lesson(4, "Edukacja dla bezpieczeństwa", "21"), lesson(5, "Język angielski", "105"),
                   lesson(6, "Biologia", "23")]
        day[1].isSubstitution = true
        day[2].isCancelled = true
        day[4].roomChanged = true
        return day
    }

    private func moment(_ time: String, updated: String = "2026-12-15 07:00") -> WidgetMoment {
        let days = [WidgetFeed.Day(date: LibrusDate.fromYMD("2026-12-15")!, lessons: tuesday),
                    WidgetFeed.Day(date: LibrusDate.fromYMD("2026-12-16")!, lessons: Array(tuesday.prefix(4)))]
        let child = WidgetFeed.Child(login: "1111111u", name: "Zosia", days: days,
                                     updated: LibrusDate.fromISO("\(updated):00"))
        return WidgetMoment(child: child, at: LibrusDate.fromISO("\(time):00")!)
    }

    private func card(_ moment: WidgetMoment, _ size: HomeScreenPlan.Size, _ width: CGFloat, _ height: CGFloat) -> some View {
        HomeScreenPlan(moment: moment, size: size)
            .padding(16)
            .frame(width: width, height: height)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 22))
    }

    func testTheWidgetsCanBeDrawn() throws {
        let moments = [
            moment("2026-12-15 07:10"), moment("2026-12-15 10:00"),
            moment("2026-12-15 16:00", updated: "2026-12-13 07:00"),
            WidgetMoment(child: nil, at: LibrusDate.fromISO("2026-12-15 10:00:00")!),
        ]
        let home = VStack(spacing: 12) {
            HStack(spacing: 12) { ForEach(0..<4) { self.card(moments[$0], .small, 158, 158) } }
            HStack(spacing: 12) { ForEach(0..<2) { self.card(moments[$0], .medium, 338, 158) } }
            HStack(spacing: 12) { ForEach(1..<3) { self.card(moments[$0], .large, 338, 354) } }
        }
        let lock = HStack(spacing: 16) {
            ForEach(0..<4) { index in
                VStack(alignment: .leading, spacing: 12) {
                    Text(moments[index].line).font(.subheadline).lineLimit(1)
                    LockScreenPlan(moment: moments[index]).frame(width: 160, height: 72)
                }
                .frame(width: 160)
            }
        }
        .foregroundStyle(.white)

        try draw(home, .light, as: "widzety-jasne")
        try draw(home, .dark, as: "widzety-ciemne")
        try draw(lock, .dark, as: "widzety-ekran-blokady")
    }

    private func draw(_ view: some View, _ scheme: ColorScheme, as name: String) throws {
        let renderer = ImageRenderer(content: view.padding(16)
            .background(Color(uiColor: .systemGray3)).environment(\.colorScheme, scheme))
        renderer.scale = 2
        let picture = try XCTUnwrap(renderer.uiImage?.pngData())
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
        try picture.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
