#if DEBUG
import SwiftUI

/// The widgets on one page, for the pictures taken in CI (`-screen widgets-small`).
/// A simulator can't be told to put a widget on its Home Screen.
struct WidgetGallery: View {
    enum Page: String {
        case small = "widgets-small", large = "widgets-large", lockScreen = "widgets-lock"

        static var asked: Page? {
            UserDefaults.standard.string(forKey: "screen").flatMap(Page.init)
        }
    }

    let page: Page

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background((page == .lockScreen ? Color(white: 0.25) : Color(uiColor: .systemGray3)).ignoresSafeArea())
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .small:
            VStack(spacing: 12) {
                HStack(spacing: 12) { card(.morning, .small); card(.midday, .small) }
                HStack(spacing: 12) { card(.outdated, .small); card(.empty, .small) }
                card(.morning, .medium)
                card(.midday, .medium)
            }
        case .large:
            VStack(spacing: 12) {
                card(.midday, .large)
                card(.outdated, .large)
            }
        case .lockScreen:
            VStack(alignment: .leading, spacing: 28) {
                ForEach(Moment.allCases, id: \.self) { moment in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(moment.shown.line).font(.subheadline)
                        LockScreenPlan(moment: moment.shown).frame(width: 160, height: 72)
                    }
                }
            }
            .foregroundStyle(.white)
        }
    }

    private func card(_ moment: Moment, _ size: HomeScreenPlan.Size) -> some View {
        HomeScreenPlan(moment: moment.shown, size: size)
            .padding(16)
            .frame(width: size == .small ? 158 : 338, height: size == .large ? 354 : 158)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

/// The states a widget can be in, on one made-up Tuesday.
private enum Moment: CaseIterable {
    case morning, midday, outdated, empty

    var shown: WidgetMoment {
        switch self {
        case .morning: return at("2026-12-15 07:10")
        case .midday: return at("2026-12-15 10:00")
        case .outdated: return at("2026-12-15 16:00", updated: "2026-12-13 07:00")
        case .empty: return WidgetMoment(child: nil, at: date("2026-12-15 10:00"))
        }
    }

    private func at(_ time: String, updated: String = "2026-12-15 07:00") -> WidgetMoment {
        let days = [WidgetFeed.Day(date: date("2026-12-15 00:00"), lessons: Self.tuesday),
                    WidgetFeed.Day(date: date("2026-12-16 00:00"), lessons: Array(Self.tuesday.prefix(4)))]
        let child = WidgetFeed.Child(login: "1111111u", name: "Zosia", days: days, updated: date(updated))
        return WidgetMoment(child: child, at: date(time))
    }

    private func date(_ text: String) -> Date {
        LibrusDate.fromISO("\(text):00") ?? .distantPast
    }

    private static let tuesday: [WidgetFeed.Lesson] = {
        var day = [
            lesson(1, "08:00", "08:45", "Matematyka", "12"),
            lesson(2, "08:55", "09:40", "Historia", "8"),
            lesson(3, "09:50", "10:35", "Wychowanie fizyczne", "sala gimn."),
            lesson(4, "10:50", "11:35", "Edukacja dla bezpieczeństwa", "21"),
            lesson(5, "11:55", "12:40", "Język angielski", "105"),
            lesson(6, "12:50", "13:35", "Biologia", "23"),
        ]
        day[1].isSubstitution = true
        day[2].isCancelled = true
        day[4].roomChanged = true
        return day
    }()

    private static func lesson(_ no: Int, _ start: String, _ end: String, _ subject: String, _ room: String) -> WidgetFeed.Lesson {
        WidgetFeed.Lesson(id: "\(no)", lessonNo: no, start: start, end: end, subject: subject, room: room)
    }
}
#endif
