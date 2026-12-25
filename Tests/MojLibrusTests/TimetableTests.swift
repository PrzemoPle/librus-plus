import XCTest
@testable import MojLibrus

/// Raw plan -> lessons, today's headline, and what counts as a change worth a
/// notification.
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
                       isCancelled: cancelled, isSubstitution: substitution, note: nil)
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

    // MARK: - Today

    func testCancelledLessonIsNeverNowOrNext() {
        let first = entry(1, "Przyroda", "08:00", "08:45", cancelled: true)
        let second = entry(2, "Matematyka", "08:55", "09:40")
        let today = TodayLessons(all: [first, second], nowMinutes: 8 * 60 + 10)

        XCTAssertEqual(today.headline, .next([second]))
        XCTAssertEqual(today.listed, [first, second], "odwołana lekcja ma być widoczna na liście")
    }

    func testBothGroupsAreShownAtTheSameHour() {
        let religion = entry(1, "Religia", "08:00", "08:45"), ethics = entry(1, "Etyka", "08:00", "08:45")
        let later = entry(2, "Matematyka", "08:55", "09:40")

        XCTAssertEqual(TodayLessons(all: [religion, ethics, later], nowMinutes: 7 * 60).headline, .next([religion, ethics]))
        XCTAssertEqual(TodayLessons(all: [religion, ethics, later], nowMinutes: 8 * 60).headline, .ongoing([religion, ethics]))
    }

    func testAnEndedDayACancelledDayAndAFreeDayAreDifferentThings() {
        let held = entry(1, "Matematyka", "08:00", "08:45")
        let cancelled = entry(1, "Matematyka", "08:00", "08:45", cancelled: true)

        XCTAssertEqual(TodayLessons(all: [held], nowMinutes: 15 * 60).headline, .finished)
        XCTAssertEqual(TodayLessons(all: [cancelled], nowMinutes: 7 * 60).headline, .allCancelled)
        XCTAssertEqual(TodayLessons(all: [], nowMinutes: 7 * 60).headline, .free)
    }

    func testTheWholeDayIsListedNotJustFourLessons() {
        let lessons = (1...7).map { entry($0, "Lekcja \($0)", String(format: "%02d:00", 7 + $0), String(format: "%02d:45", 7 + $0)) }

        XCTAssertEqual(TodayLessons(all: lessons, nowMinutes: 7 * 60).listed.count, 7)
        XCTAssertEqual(TodayLessons(all: lessons, nowMinutes: 12 * 60).listed.count, 3)
        XCTAssertEqual(TodayLessons(all: lessons, nowMinutes: 20 * 60).listed.count, 7)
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
