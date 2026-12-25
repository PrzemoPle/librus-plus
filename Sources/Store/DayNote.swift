import Foundation

/// One line under a child's lessons: something that differs from the regular plan,
/// or a Terminarz entry for that day.
struct DayNote: Identifiable, Equatable {
    enum Kind: Equatable {
        case cancelled, substitution, moved, room
        case test, event
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String?
    /// The Terminarz entry behind the line; nil for a change in the plan.
    let eventID: Int?
    /// Minutes since midnight, so a test stands next to the lesson it is written on.
    /// Nil when Librus gives no time: then it goes last and lasts all day.
    fileprivate let start: Int?
    fileprivate let end: Int?

    /// True once there is nothing left to prepare for. `minutes` is nil for a day ahead.
    func isOver(at minutes: Int?) -> Bool {
        guard let minutes, let end else { return false }
        return minutes >= end
    }

    /// Everything worth knowing about the day, in the order it happens.
    static func all(entries: [TimetableEntry], events: [CalendarEvent]) -> [DayNote] {
        // "Wszystkie lekcje odwołane" already says it; no need for a row per lesson.
        let isAllCancelled = entries.allSatisfy(\.isCancelled)
        let changes = entries.compactMap { entry -> DayNote? in
            entry.isCancelled && isAllCancelled ? nil : change(in: entry)
        }
        let planned = events.map { event -> DayNote in
            let slot = lesson(of: event, in: entries)
            let time = event.time.flatMap(LibrusDate.minutesOfDay)
            return DayNote(
                id: "event-\(event.id)", kind: event.isTest ? .test : .event,
                title: event.headline, detail: event.detail(lessonNo: event.lessonNo ?? slot?.lessonNo),
                eventID: event.id, start: slot?.startMinutes ?? time, end: slot?.endMinutes ?? time)
        }
        return (changes + planned).enumerated()
            .sorted { ($0.element.start ?? .max, $0.offset) < ($1.element.start ?? .max, $1.offset) }
            .map(\.element)
    }

    /// By number, or by subject when the teacher left the number out.
    private static func lesson(of event: CalendarEvent, in entries: [TimetableEntry]) -> TimetableEntry? {
        if let no = event.lessonNo { return entries.first { $0.lessonNo == no } }
        guard event.time == nil, let subject = event.subject else { return nil }
        return entries.first { $0.subject == subject && !$0.isCancelled }
    }

    private static func change(in entry: TimetableEntry) -> DayNote? {
        let kind: Kind, label: String
        var details = ["\(entry.lessonNo). lekcja"]
        if entry.isCancelled {
            (kind, label) = (.cancelled, "Odwołana")
            if let start = entry.startMinutes { details.append(LibrusDate.clock(start)) }
        } else if let from = entry.originalDate {
            (kind, label) = (.moved, "Przeniesiona")
            details.append("było: \(from.formattedPL("EEEE, d MMM"))")
        } else if entry.isSubstitution {
            (kind, label) = (.substitution, "Zastępstwo")
            if let teacher = entry.teacher { details.append(teacher) }
            if let original = entry.originalSubject { details.append("było: \(original)") }
        } else if entry.roomChanged {
            (kind, label) = (.room, "Zmiana sali")
        } else {
            return nil
        }
        if !entry.isCancelled, entry.roomChanged, let room = entry.classroom, let was = entry.originalClassroom {
            details.append("\(RoomLabel.text(room)) zamiast \(was)")
        }
        return DayNote(id: "lesson-\(entry.id)", kind: kind, title: "\(label): \(entry.subject)",
                       detail: details.joined(separator: ", "), eventID: nil,
                       start: entry.startMinutes, end: entry.endMinutes)
    }
}

extension CalendarEvent {
    /// "Sprawdzian, Matematyka"; the content itself when Librus gives neither.
    var headline: String {
        let parts = [namedCategory, subject].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        return trimmedContent.isEmpty ? "Wpis w terminarzu" : trimmedContent
    }

    /// "1. lekcja: ułamki zwykłe", "17:30, sala 12", or only the half that is known.
    func detail(lessonNo: Int?) -> String? {
        let what = trimmedContent == headline ? "" : contentWithoutCategory
        if let lessonNo { return what.isEmpty ? "\(lessonNo). lekcja" : "\(lessonNo). lekcja: \(what)" }
        let clock = time.flatMap(LibrusDate.minutesOfDay).map(LibrusDate.clock)
        let parts = [clock, what].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Teachers tend to type "Kartkówka: Present Perfect" into an entry filed under
    /// "Kartkówka"; the headline has said that word already.
    private var contentWithoutCategory: String {
        guard let category = namedCategory,
              let prefix = trimmedContent.range(of: "\(category):", options: [.anchored, .caseInsensitive]) else {
            return trimmedContent
        }
        return trimmedContent[prefix.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Something to study for, as opposed to a trip or a meeting.
    var isTest: Bool {
        let text = (namedCategory ?? content).lowercased()
        return Self.testWords.contains { text.contains($0) }
    }

    private static let testWords = ["sprawdzian", "kartkówk", "klasówk", "praca klasowa", "test", "egzamin"]

    /// "Inne" says nothing; the content does.
    private var namedCategory: String? {
        category.flatMap { ["inne", "inny"].contains($0.lowercased()) ? nil : $0 }
    }

    private var trimmedContent: String { content.trimmingCharacters(in: .whitespacesAndNewlines) }
}
