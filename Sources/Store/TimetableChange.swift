import Foundation

/// A single thing that differs from the regular plan — the unit the timetable
/// notification counts and remembers.
struct TimetableChange: Equatable {
    /// Raw values are part of the stored signature; don't change them.
    enum Kind: String {
        case cancelled = "C", substitution = "S", room = "R"
    }

    let date: Date
    let kind: Kind
    let entry: TimetableEntry

    /// What "already seen" is remembered by. A lesson moved to yet another room is
    /// news again, so the room is part of it.
    var signature: String {
        let base = "\(LibrusDate.ymdString(date))#\(entry.lessonNo)#\(kind.rawValue)#\(entry.subject)"
        return kind == .room ? "\(base)#\(entry.classroom ?? "")" : base
    }

    /// One line of the notification.
    var summary: String {
        let what: String
        switch kind {
        case .cancelled: what = "odwołane"
        case .substitution: what = "zastępstwo"
        case .room: what = "sala \(entry.classroom ?? "?") zamiast \(entry.originalClassroom ?? "?")"
        }
        return "\(date.dayMonthShort): \(what) — \(entry.subject) (lekcja \(entry.lessonNo))"
    }

    /// Every change from `today` on, in plan order. A substitute in a different
    /// room is two changes: either half can be announced later than the other.
    static func upcoming(in days: [TimetableDay], from today: Date = LibrusDate.today) -> [TimetableChange] {
        var seen: Set<String> = []
        return days.filter { $0.date >= today }.sorted { $0.date < $1.date }
            .flatMap { day in day.entries.flatMap { changes(of: $0, on: day.date) } }
            .filter { seen.insert($0.signature).inserted }
    }

    private static func changes(of entry: TimetableEntry, on date: Date) -> [TimetableChange] {
        if entry.isCancelled { return [TimetableChange(date: date, kind: .cancelled, entry: entry)] }
        var kinds: [Kind] = []
        if entry.isSubstitution { kinds.append(.substitution) }
        if entry.roomChanged { kinds.append(.room) }
        return kinds.map { TimetableChange(date: date, kind: $0, entry: entry) }
    }
}
