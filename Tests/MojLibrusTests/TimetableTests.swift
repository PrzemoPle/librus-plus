import XCTest
@testable import MojLibrus

/// Raw plan -> lessons, what is said about a day, and what counts as a change worth
/// a notification.
final class TimetableTests: XCTestCase {
    private let account = "test-timetable"

    override func setUp() {
        super.setUp()
        Cache.clearAll()
    }

    override func tearDown() {
        Cache.clearAll()
        super.tearDown()
    }

    private func day(_ ymd: String) -> Date { LibrusDate.fromYMD(ymd)! }

    private func entry(
        _ no: Int, _ subject: String, _ start: String, _ end: String, room: String? = "12", was: String? = nil,
        cancelled: Bool = false, substitution: Bool = false
    ) -> TimetableEntry {
        TimetableEntry(id: "\(no)-\(subject)", lessonNo: no, start: start, end: end, subject: subject,
                       teacher: "Anna Wiśniewska", classroom: room, originalClassroom: was, originalDate: nil,
                       isCancelled: cancelled, isSubstitution: substitution)
    }

    /// One lesson with the given extra fields, the way it comes from Librus.
    private func mapped(_ fields: String) throws -> TimetableEntry {
        let json = """
        {"Timetable":{"2026-12-21":[[{"LessonNo":1,"HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":1,"Name":"Etyka"},
          "Teacher":{"Id":5,"FirstName":"Katarzyna","LastName":"Dąbrowska"},\(fields)}]]}}
        """
        let raw = try JSONDecoder().decode(RawTimetableResponse.self, from: Data(json.utf8))
        return try XCTUnwrap(TimetableMapper.days(from: raw.days, rooms: LookupTable()).first?.entries.first)
    }

    // MARK: - Mapping

    func testLessonsSharingAnHourAreAllDistinct() throws {
        // Arrange — two groups at 8:00, plus the same lesson listed twice by Librus.
        let json = """
        {"Timetable":{"2026-12-21":[[
          {"LessonNo":1,"HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":1,"Name":"Religia"},"Teacher":{"Id":5}},
          {"LessonNo":1,"HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":2,"Name":"Etyka"},"Teacher":{"Id":6}},
          {"LessonNo":1,"HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":2,"Name":"Etyka"},"Teacher":{"Id":6}}
        ]]}}
        """
        let raw = try JSONDecoder().decode(RawTimetableResponse.self, from: Data(json.utf8))

        // Act
        let entries = try XCTUnwrap(TimetableMapper.days(from: raw.days, rooms: LookupTable()).first).entries

        // Assert
        XCTAssertEqual(entries.map(\.subject).sorted(), ["Etyka", "Etyka", "Religia"])
        XCTAssertEqual(Set(entries.map(\.id)).count, 3)
    }

    func testRoomNameComesFromTheDictionaryWhenThePlanHasOnlyItsId() throws {
        let json = #"{"Timetable":{"2026-12-21":[[{"LessonNo":1,"HourFrom":"08:00","HourTo":"08:45","Classroom":{"Id":9}}]]}}"#
        let raw = try JSONDecoder().decode(RawTimetableResponse.self, from: Data(json.utf8))

        let days = TimetableMapper.days(from: raw.days, rooms: LookupTable([9: "sala gimn."]))

        XCTAssertEqual(days.first?.entries.first?.classroom, "sala gimn.")
    }

    func testASubstitutionSaysWhoTeachesAndWhatWasPlanned() throws {
        let entry = try mapped(#""IsSubstitutionClass":true,"OrgSubject":{"Id":2,"Name":"Historia"},"OrgTeacher":{"Id":6,"FirstName":"Ewa","LastName":"Kamińska"}"#)

        XCTAssertEqual(entry.subject, "Etyka")
        XCTAssertEqual(entry.teacher, "Katarzyna Dąbrowska")
        XCTAssertEqual(entry.change, .substitution)
        XCTAssertEqual(entry.originalSubject, "Historia")
        XCTAssertEqual(entry.originalTeacher, "Ewa Kamińska")
        XCTAssertEqual(entry.planned, "było: Historia, Ewa Kamińska")
    }

    func testASubstituteForTheSameSubjectIsNamedAsOne() throws {
        let another = try mapped(#""IsSubstitutionClass":true,"OrgTeacher":{"Id":6,"FirstName":"Ewa","LastName":"Kamińska"}"#)
        let same = try mapped(#""IsSubstitutionClass":true,"OrgTeacher":{"Id":5,"FirstName":"Katarzyna","LastName":"Dąbrowska"}"#)

        XCTAssertEqual(another.planned, "za: Ewa Kamińska")
        XCTAssertNil(same.planned)
    }

    func testAnOrdinaryAndACancelledLessonHaveNothingPlannedInstead() throws {
        let original = #""OrgSubject":{"Id":2,"Name":"Historia"},"OrgTeacher":{"Id":6,"FirstName":"Ewa","LastName":"Kamińska"}"#

        let ordinary = try mapped(original), cancelled = try mapped(original + #","IsCanceled":true"#)

        XCTAssertNil(ordinary.change)
        XCTAssertNil(ordinary.originalTeacher)
        XCTAssertEqual(cancelled.change, .cancelled)
        XCTAssertNil(cancelled.planned)
    }

    func testAPlanSavedByAnOlderVersionStillOpens() throws {
        // Arrange — written by 1.5.0: it had a note and no original teacher.
        let saved = """
        {"id":"1","lessonNo":1,"start":"08:00","end":"08:45","subject":"Etyka","isCancelled":false,"isSubstitution":true,
         "note":"Zastępstwo (było: Historia) Ewa Kamińska","originalSubject":"Historia"}
        """

        let entry = try JSONDecoder().decode(TimetableEntry.self, from: Data(saved.utf8))

        XCTAssertEqual(entry.planned, "było: Historia")
    }

    func testRoomIsWrittenInWords() {
        XCTAssertEqual(entry(1, "Etyka", "08:00", "08:45").roomText, "sala 12")
        XCTAssertEqual(entry(1, "Etyka", "08:00", "08:45", room: "15", was: "31").roomText, "sala 15 zamiast 31")
        XCTAssertNil(entry(1, "Etyka", "08:00", "08:45", room: nil).roomText)
    }

    // MARK: - One day

    func testCancelledLessonIsNeverNowOrNextAndDoesNotCountAsAnHour() {
        let first = entry(1, "Przyroda", "08:00", "08:45", cancelled: true)
        let second = entry(2, "Matematyka", "08:55", "09:40")

        XCTAssertEqual(DayLessons(all: [first, second], nowMinutes: 8 * 60 + 10).headline, .starts([second]))
        XCTAssertEqual(DayLessons(all: [first, second]).hours, "8:55–9:40")
        XCTAssertEqual(DayLessons(all: [first, second]).summary, "1 lekcja: Matematyka, sala 12")
    }

    func testBothGroupsAreShownAtTheSameHour() {
        let religion = entry(1, "Religia", "08:00", "08:45", room: nil), ethics = entry(1, "Etyka", "08:00", "08:45", room: nil)
        let later = entry(2, "Matematyka", "08:55", "09:40")
        func lessons(at minutes: Int?) -> DayLessons { DayLessons(all: [religion, ethics, later], nowMinutes: minutes) }

        XCTAssertEqual(lessons(at: nil).summary, "2 lekcje, pierwsza: Religia lub Etyka")
        XCTAssertEqual(lessons(at: 7 * 60).headline, .starts([religion, ethics]))
        XCTAssertEqual(lessons(at: 8 * 60).summary, "Teraz: Religia lub Etyka, do\u{00A0}8:45")
        XCTAssertEqual(lessons(at: 8 * 60 + 50).summary, "Następna o\u{00A0}8:55: Matematyka, sala 12")
    }

    func testAnEndedDayACancelledDayAndAFreeDayAreDifferentThings() {
        let held = entry(1, "Matematyka", "08:00", "08:45")
        let cancelled = entry(1, "Matematyka", "08:00", "08:45", cancelled: true)

        XCTAssertEqual(DayLessons(all: [held], nowMinutes: 15 * 60).headline, .finished)
        XCTAssertEqual(DayLessons(all: [cancelled], nowMinutes: 7 * 60).headline, .allCancelled)
        XCTAssertEqual(DayLessons(all: [], nowMinutes: 7 * 60).headline, .free)

        // A cancelled day is news until the hour it would have ended.
        XCTAssertFalse(DayLessons(all: [cancelled], nowMinutes: 7 * 60).isOver)
        XCTAssertTrue(DayLessons(all: [cancelled], nowMinutes: 8 * 60 + 45).isOver)
        XCTAssertNil(DayLessons(all: [cancelled]).hours)
    }

    // MARK: - Changes

    func testRoomChangeCountsAsAChange() {
        let today = day("2026-12-21")
        let plan = TimetableDay(date: today, entries: [
            entry(1, "Matematyka", "08:00", "08:45"),
            entry(2, "Informatyka", "08:55", "09:40", room: "15", was: "31"),
            entry(3, "Historia", "09:50", "10:35", cancelled: true),
            entry(4, "Etyka", "10:50", "11:35", room: "8", was: "9", substitution: true),
        ])

        let changes = TimetableChange.upcoming(in: [plan], from: today)

        XCTAssertEqual(changes.map(\.kind), [.room, .cancelled, .substitution, .room])
        XCTAssertTrue(changes[0].summary.contains("sala 15 zamiast 31"), changes[0].summary)
    }

    func testAnotherRoomIsNewsAgainAndThePastIsNot() {
        let today = day("2026-12-21")
        func signature(room: String) -> String? {
            TimetableChange.upcoming(
                in: [TimetableDay(date: today, entries: [entry(2, "Informatyka", "08:55", "09:40", room: room, was: "31")])],
                from: today).first?.signature
        }

        XCTAssertNotEqual(signature(room: "15"), signature(room: "16"))
        XCTAssertEqual(TimetableChange.upcoming(
            in: [TimetableDay(date: day("2026-12-18"), entries: [entry(1, "Historia", "08:00", "08:45", cancelled: true)])],
            from: today), [])
    }

    func testRoomChangesFromBeforeTheUpdateAreNotAnnounced() {
        // Arrange — a phone upgraded from 1.3.2, which never recorded room changes.
        let today = day("2026-12-21")
        let changes = TimetableChange.upcoming(in: [TimetableDay(date: today, entries: [
            entry(2, "Informatyka", "08:55", "09:40", room: "15", was: "31"),
            entry(3, "Historia", "09:50", "10:35", cancelled: true),
        ])], from: today)
        let seen = SeenStores(account: account)
        seen.timetableChanges.establishBaseline([])

        // Act / Assert — the cancellation is news, the old room change is not.
        XCTAssertEqual(seen.newTimetableChanges(in: changes).map(\.kind), [.cancelled])
        seen.markTimetableChangesSeen(changes)
        XCTAssertEqual(seen.newTimetableChanges(in: changes), [])

        // A room change that comes later is announced.
        let later = TimetableChange.upcoming(in: [TimetableDay(date: today, entries: [
            entry(5, "Muzyka", "11:45", "12:30", room: "2", was: "4"),
        ])], from: today)
        XCTAssertEqual(seen.newTimetableChanges(in: later).map(\.kind), [.room])
    }
}
