import Foundation

/// One day of the Terminarz with everything written in it.
struct EventDay: Identifiable {
    /// Nil for entries Librus gave no date for.
    let date: Date?
    let events: [CalendarEvent]

    var id: Date? { date }

    /// In date order; entries without a date go last.
    static func grouped(_ events: [CalendarEvent]) -> [EventDay] {
        Dictionary(grouping: events) { $0.date.map { LibrusDate.calendar.startOfDay(for: $0) } }
            .map { EventDay(date: $0.key, events: $0.value) }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// "Jutro, środa 16 grudnia", "Piątek 18 grudnia".
    func title(now: Date) -> String {
        guard let date else { return "Bez daty" }
        let day = date.dayMonth(now: now)
        switch LibrusDate.days(from: now, to: date) {
        case -1: return "Wczoraj, \(date.weekdayName) \(day)"
        case 0: return "Dziś, \(date.weekdayName) \(day)"
        case 1: return "Jutro, \(date.weekdayName) \(day)"
        default: return "\(date.weekdayName.capitalized) \(day)"
        }
    }
}
