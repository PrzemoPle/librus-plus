import XCTest
@testable import MojLibrus

/// What the screens say in words: day headings, counts, attendance, and the sentences
/// VoiceOver reads.
final class WordingTests: XCTestCase {
    private let now = LibrusDate.fromYMD("2026-12-15")!.addingTimeInterval(20 * 3600) // Tuesday, 20:00

    private func day(_ ymd: String) -> Date { LibrusDate.fromYMD(ymd)! }

    private func event(
        _ id: Int, _ date: Date?, _ content: String = "ułamki", category: String? = nil, subject: String? = nil,
        teacher: String? = nil, lesson: Int? = nil
    ) -> CalendarEvent {
        CalendarEvent(id: id, date: date, content: content, category: category, subject: subject, teacher: teacher,
                      lessonNo: lesson, time: nil)
    }

    private func attendance(
        _ kind: AttendanceKind, _ typeName: String = "", date: Date? = nil, lesson: Int? = nil, subject: String? = nil
    ) -> AttendanceItem {
        AttendanceItem(id: 1, kind: kind, typeName: typeName, date: date, lessonNo: lesson, subjectName: subject,
                       semester: 1)
    }

    // MARK: - Terminarz

    func testDaysAreNamedTheWayPeopleNameThem() {
        func title(_ ymd: String) -> String { EventDay(date: day(ymd), events: []).title(now: now) }

        XCTAssertEqual(title("2026-12-14"), "Wczoraj, poniedziałek 14 grudnia")
        XCTAssertEqual(title("2026-12-15"), "Dziś, wtorek 15 grudnia")
        XCTAssertEqual(title("2026-12-16"), "Jutro, środa 16 grudnia")
        XCTAssertEqual(title("2026-12-18"), "Piątek 18 grudnia")
        XCTAssertEqual(title("2027-01-08"), "Piątek 8 stycznia 2027")
        XCTAssertEqual(EventDay(date: nil, events: []).title(now: now), "Bez daty")
    }

    func testEventsAreGroupedByDayAndTheUndatedGoLast() {
        let evening = day("2026-12-16").addingTimeInterval(18 * 3600)

        let days = EventDay.grouped([
            event(1, nil), event(2, day("2026-12-18")), event(3, day("2026-12-16")), event(4, evening),
        ])

        XCTAssertEqual(days.map { $0.events.map(\.id) }, [[3, 4], [2], [1]])
        XCTAssertEqual(days.map(\.date), [day("2026-12-16"), day("2026-12-18"), nil])
    }

    // MARK: - Counts

    func testPolishPlurals() {
        let words = [0, 1, 2, 4, 5, 12, 14, 21, 22, 25, 112].map { Plural.text($0, "lekcja", "lekcje", "lekcji") }

        XCTAssertEqual(words, [
            "0 lekcji", "1 lekcja", "2 lekcje", "4 lekcje", "5 lekcji", "12 lekcji", "14 lekcji", "21 lekcji",
            "22 lekcje", "25 lekcji", "112 lekcji",
        ])
    }

    // MARK: - Frekwencja

    func testAbsencesAreTheOnesInTheList() {
        // Arrange — six lates cost two absences in the percentage, not in the count.
        let kinds: [AttendanceKind] = [.absent, .absentExcused, .absentExcused] + Array(repeating: .belated, count: 6)
            + Array(repeating: .present, count: 11)

        let summary = AttendanceSummary(kinds.map { attendance($0) })

        XCTAssertEqual(summary.absent, 1)
        XCTAssertEqual(summary.absentExcused, 2)
        XCTAssertEqual(summary.belated, 6)
        XCTAssertEqual(summary.latesCountedAsAbsence, 2)
        XCTAssertEqual(summary.attendancePercent ?? 0, 75, accuracy: 0.001) // (11 + 4) / 20
    }

    func testAbsencesAreWrittenInWords() {
        func words(_ kinds: [AttendanceKind]) -> String? {
            AttendanceSummary(kinds.map { attendance($0) }).absencesInWords?.replacingOccurrences(of: "\u{00A0}", with: " ")
        }

        XCTAssertEqual(words([.absent, .absent, .absentExcused, .belated, .belated, .belated]),
                       "2 nieusprawiedliwione, 1 usprawiedliwiona, 3 spóźnienia")
        XCTAssertEqual(words([.belated, .present]), "1 spóźnienie")
        XCTAssertNil(words([.present, .released]))
        XCTAssertNil(AttendanceSummary().attendancePercent)
    }

    func testAbbreviationsFromLibrusAreSpelledOut() {
        XCTAssertEqual(attendance(.absentExcused, "Nieobecność uspr.").typeInWords, "Nieobecność usprawiedliwiona")
        XCTAssertEqual(attendance(.belated).typeInWords, "Spóźnienie")
        XCTAssertEqual(attendance(.released, "Zawody sportowe").typeInWords, "Zawody sportowe")
    }

    // MARK: - VoiceOver

    func testAMessageIsReadWithWhatTheDotAndTheClipShow() {
        let message = MessageItem(id: 1, subject: "Wyjście do teatru", correspondent: "Wiśniewska Anna",
                                  sentDate: day("2026-12-14"), readDateServer: nil, hasAttachments: true, body: nil)

        XCTAssertEqual(Spoken.message(message, isUnread: true, hasDraft: true, now: now),
                       "Nieprzeczytana, Wiśniewska Anna, Wyjście do teatru, ma załącznik, niewysłana odpowiedź, wczoraj")
        XCTAssertEqual(Spoken.message(message, isUnread: false, now: now),
                       "Wiśniewska Anna, Wyjście do teatru, ma załącznik, wczoraj")
    }

    func testAnAnnouncementIsReadWithAFullDate() {
        let item = AnnouncementItem(id: "1", subject: "", content: "", author: "Dyrekcja", date: day("2026-12-10"),
                                    wasReadOnServer: false)

        XCTAssertEqual(Spoken.announcement(item, isUnread: true, now: now),
                       "Nieprzeczytane, bez tematu, Dyrekcja, 10 grudnia")
    }

    func testAttendanceEventsAndNotesAreReadInWords() {
        let absence = attendance(.absent, date: day("2026-12-15"), lesson: 3, subject: "Historia")
        let test = event(1, day("2026-12-16"), "Sprawdzian: ułamki", category: "Sprawdzian", subject: "Matematyka",
                         teacher: "Anna Wiśniewska", lesson: 2)
        let note = NoteItem(id: 1, text: "Pomoc koledze.", category: "Pochwała", teacher: "Olga Mazur",
                            date: day("2025-12-11"), kind: .positive)

        XCTAssertEqual(Spoken.attendance(absence, now: now), "Nieobecność, Historia, dziś, lekcja 3")
        XCTAssertEqual(Spoken.event(test), "Sprawdzian, Matematyka, 2. lekcja: ułamki, Anna Wiśniewska")
        XCTAssertEqual(Spoken.note(note, now: now),
                       "Uwaga pozytywna, Pochwała, Pomoc koledze., 11 grudnia 2025, Olga Mazur")
    }

    func testALessonIsReadWithWhatChanged() {
        func lesson(cancelled: Bool = false, substitution: Bool = false) -> TimetableEntry {
            TimetableEntry(id: "1", lessonNo: 3, start: "09:50", end: "10:35", subject: "Etyka",
                           teacher: "Katarzyna Dąbrowska", classroom: "15", originalClassroom: "31", originalDate: nil,
                           isCancelled: cancelled, isSubstitution: substitution, originalSubject: "Historia",
                           originalTeacher: "Ewa Kamińska")
        }

        XCTAssertEqual(
            Spoken.lesson(lesson(substitution: true), isOngoing: true),
            "3. lekcja, Etyka, trwa teraz, Zastępstwo, było: Historia, Ewa Kamińska, 9:50 do 10:35, "
                + "Katarzyna Dąbrowska, sala 15 zamiast 31")
        XCTAssertTrue(Spoken.lesson(lesson(cancelled: true), isOngoing: false).hasPrefix("3. lekcja, Etyka, Lekcja odwołana, 9:50"))
    }
}
