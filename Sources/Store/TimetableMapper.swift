import Foundation

/// Raw timetable -> what the app shows. Shared by the screens and the background
/// check, so both see the same lessons and the same changes.
enum TimetableMapper {
    static func days(from raw: [String: [[RawLesson]]], rooms: LookupTable<String>) -> [TimetableDay] {
        raw.keys.sorted().compactMap { key in
            guard let date = LibrusDate.fromYMD(key) else { return nil }
            var taken: [String: Int] = [:]
            let entries = (raw[key] ?? []).flatMap { $0 }
                .compactMap { lesson -> TimetableEntry? in
                    guard let slot = slot(of: lesson) else { return nil }
                    let repeats = taken[slot, default: 0]
                    taken[slot] = repeats + 1
                    return entry(lesson, date: date, id: repeats == 0 ? slot : "\(slot)-\(repeats + 1)", rooms: rooms)
                }
                .sorted { ($0.lessonNo, $0.start, $0.id) < ($1.lessonNo, $1.start, $1.id) }
            return TimetableDay(date: date, entries: entries)
        }
    }

    /// Identity of a lesson within its day. One slot can hold several lessons (the
    /// class split into groups, a cancelled lesson next to its replacement), so the
    /// hour alone is not enough: SwiftUI would draw the first one twice.
    private static func slot(of lesson: RawLesson) -> String? {
        guard let no = lesson.lessonNo, let from = lesson.hourFrom else { return nil }
        return "\(no)-\(from)-\(lesson.subject?.name ?? "")-\(lesson.teacher?.id ?? -1)"
    }

    private static func entry(
        _ l: RawLesson, date: Date, id: String, rooms: LookupTable<String>
    ) -> TimetableEntry? {
        guard let no = l.lessonNo, let from = l.hourFrom, let to = l.hourTo else { return nil }
        // A substitution whose `OrgDate` is a different day is really a lesson
        // moved from that day, not a same-day teacher/subject swap.
        let orgDate = LibrusDate.fromYMD(l.orgDate)
        let moved = l.isSubstitution && orgDate != nil && !LibrusDate.isSameDay(orgDate!, date)

        return TimetableEntry(
            id: id, lessonNo: no, start: from, end: to,
            subject: l.subject?.name ?? "—",
            teacher: l.teacher?.displayName,
            classroom: roomName(l.classroom, rooms),
            originalClassroom: roomName(l.orgClassroom, rooms),
            originalDate: moved ? orgDate : nil,
            isCancelled: l.isCancelled,
            isSubstitution: l.isSubstitution,
            note: note(for: l, movedFrom: moved ? orgDate : nil),
            originalSubject: l.isSubstitution ? replacedSubject(of: l) : nil
        )
    }

    /// Name of the planned subject when it isn't the one taking place.
    private static func replacedSubject(of l: RawLesson) -> String? {
        guard let name = l.orgSubject?.name, !name.isEmpty, name != l.subject?.name else { return nil }
        return name
    }

    private static func note(for l: RawLesson, movedFrom orgDate: Date?) -> String? {
        if l.isCancelled { return "Lekcja odwołana" }
        guard l.isSubstitution else { return nil }

        var parts = [orgDate == nil ? "Zastępstwo" : "Przeniesiona"]
        if let orgDate {
            parts.append("(było: \(orgDate.weekdayName.capitalized) \(orgDate.dayMonthShort))")
        }
        if let orgName = replacedSubject(of: l) {
            parts.append(orgDate == nil ? "(było: \(orgName))" : "— \(orgName)")
        }
        if let orgTeacher = l.orgTeacher?.displayName { parts.append(orgTeacher) }
        return parts.joined(separator: " ")
    }

    /// Librus usually inlines `Classroom.Name`, but some schools return only
    /// `Classroom.Id` — fall back to the `Classrooms` lookup table then.
    private static func roomName(_ ref: NamedRef?, _ rooms: LookupTable<String>) -> String? {
        guard let ref else { return nil }
        if let name = ref.name, !name.isEmpty { return name }
        guard let mapped = rooms[ref.id], !mapped.isEmpty else { return nil }
        return mapped
    }
}
