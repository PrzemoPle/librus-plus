import Foundation

/// The plan as the widgets need it.
extension WidgetFeed.Day {
    private static let maximumWeeks = 4

    /// From today on, week after week for as long as the next one is on the phone:
    /// past a gap nobody knows whether there are lessons. Librus may leave out a day
    /// without lessons, but the week it belongs to is known.
    static func upcoming(in weeks: [String: [TimetableDay]], from today: Date = LibrusDate.today) -> [WidgetFeed.Day] {
        var days: [WidgetFeed.Day] = []
        var monday = LibrusDate.weekStart(of: today)
        for _ in 0..<maximumWeeks {
            guard let week = weeks[LibrusDate.ymdString(monday)] else { break }
            days += (0..<7).map { offset in
                let date = LibrusDate.addDays(offset, to: monday)
                let entries = week.first { LibrusDate.isSameDay($0.date, date) }?.entries ?? []
                return WidgetFeed.Day(date: date, lessons: entries.map(WidgetFeed.Lesson.init))
            }
            monday = LibrusDate.addDays(7, to: monday)
        }
        return days.filter { $0.date >= today }
    }
}

extension WidgetFeed.Lesson {
    init(_ entry: TimetableEntry) {
        self.init(id: entry.id, lessonNo: entry.lessonNo, start: entry.start, end: entry.end,
                  subject: entry.subject, room: entry.classroom, isCancelled: entry.isCancelled,
                  isSubstitution: entry.isSubstitution, isMoved: entry.isMoved, roomChanged: entry.roomChanged)
    }
}
