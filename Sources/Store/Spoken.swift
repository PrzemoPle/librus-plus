import Foundation

/// What VoiceOver reads for a row. A dot, a colour or struck-out text says nothing out
/// loud, so it is put into words here, with the most useful part first.
enum Spoken {
    static func message(_ message: MessageItem, isUnread: Bool, hasDraft: Bool = false, now: Date = Date()) -> String {
        joined([
            isUnread ? "Nieprzeczytana" : nil,
            message.correspondent,
            message.subject.isEmpty ? "bez tematu" : message.subject,
            message.hasAttachments ? "ma załącznik" : nil,
            hasDraft ? "niewysłana odpowiedź" : nil,
            message.sentDate.map { day($0, now: now) },
        ])
    }

    static func announcement(_ item: AnnouncementItem, isUnread: Bool, now: Date = Date()) -> String {
        joined([
            isUnread ? "Nieprzeczytane" : nil,
            item.subject.isEmpty ? "bez tematu" : item.subject,
            item.author,
            item.date.map { day($0, now: now) },
        ])
    }

    static func attendance(_ item: AttendanceItem, now: Date = Date()) -> String {
        joined([
            item.typeInWords,
            item.subjectName,
            item.date.map { day($0, now: now) },
            item.lessonNo.map { "lekcja \($0)" },
        ])
    }

    /// The day itself is the heading above the row.
    static func event(_ event: CalendarEvent) -> String {
        joined([event.headline, event.detail(lessonNo: event.lessonNo), event.teacher])
    }

    static func note(_ note: NoteItem, now: Date = Date()) -> String {
        let kind: String
        switch note.kind {
        case .positive: kind = "Uwaga pozytywna"
        case .negative: kind = "Uwaga negatywna"
        case .neutral: kind = "Uwaga"
        }
        return joined([kind, note.category, note.text, note.date.map { day($0, now: now) }, note.teacher])
    }

    static func lesson(_ entry: TimetableEntry, isOngoing: Bool) -> String {
        let hours = [entry.startMinutes, entry.endMinutes].compactMap { $0 }.map(LibrusDate.clock)
        return joined([
            "\(entry.lessonNo). lekcja",
            entry.subject,
            isOngoing ? "trwa teraz" : nil,
            entry.change?.title,
            entry.planned,
            hours.joined(separator: " do "),
            entry.teacher,
            entry.roomText,
        ])
    }

    /// "dziś", "wczoraj", "11 grudnia": in full, because "11 gru" is read letter by letter.
    private static func day(_ date: Date, now: Date) -> String {
        switch LibrusDate.days(from: now, to: date) {
        case 0: return "dziś"
        case -1: return "wczoraj"
        default: return date.dayMonth(now: now)
        }
    }

    private static func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
