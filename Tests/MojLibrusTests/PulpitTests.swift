import XCTest
@testable import MojLibrus

/// What the family Pulpit says: which day it is about, what is unusual that day, what
/// waits to be read and what is coming.
final class PulpitTests: XCTestCase {
    private let zosia = FakeFamily.zosia, stas = FakeFamily.stas

    /// "2026-12-18" (a Friday), optionally at an hour.
    private func at(_ ymd: String, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        LibrusDate.fromYMD(ymd)!.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    private func entry(
        _ no: Int, _ subject: String, _ start: String, _ end: String, teacher: String? = nil,
        cancelled: Bool = false, substitution: Bool = false, instead original: String? = nil
    ) -> TimetableEntry {
        TimetableEntry(id: "\(no)-\(subject)", lessonNo: no, start: start, end: end, subject: subject,
                       teacher: teacher, classroom: nil, originalClassroom: nil, originalDate: nil,
                       isCancelled: cancelled, isSubstitution: substitution, note: nil, originalSubject: original)
    }

    private func event(
        _ id: Int, _ ymd: String?, _ content: String, category: String? = nil, subject: String? = nil,
        lesson: Int? = nil, time: String? = nil
    ) -> CalendarEvent {
        CalendarEvent(id: id, date: ymd.map { at($0) }, content: content, category: category, subject: subject,
                      teacher: nil, lessonNo: lesson, time: time)
    }

    /// Lessons 8:00–13:30 on the days given, nothing on the others.
    private func plan(_ days: String...) -> (Date) -> DayPlan {
        let lessons = [entry(1, "Matematyka", "08:00", "08:45"), entry(7, "Muzyka", "12:45", "13:30")]
        return { .known(days.contains(LibrusDate.ymdString($0)) ? lessons : []) }
    }

    // MARK: - Which day

    func testTheDayChangesOnlyAfterTheLastChildsLastLesson() {
        let short = plan("2026-12-17", "2026-12-18")
        let long: (Date) -> DayPlan = { _ in .known([self.entry(1, "Historia", "08:00", "15:20")]) }

        XCTAssertEqual(SchoolDay.shown(now: at("2026-12-17", 13, 29), plans: [short]), .init(date: at("2026-12-17")))
        XCTAssertEqual(SchoolDay.shown(now: at("2026-12-17", 13, 30), plans: [short]), .init(date: at("2026-12-18")))
        XCTAssertEqual(SchoolDay.shown(now: at("2026-12-17", 13, 30), plans: [short, long]), .init(date: at("2026-12-17")))
        XCTAssertEqual(SchoolDay.shown(now: at("2026-12-17", 15, 20), plans: [short, long]), .init(date: at("2026-12-18")))
    }

    func testTheWeekendShowsMondayWithoutExplanations() {
        let monday = SchoolDay.Shown(date: at("2026-12-21"))
        let family = [plan("2026-12-18", "2026-12-21"), plan("2026-12-18", "2026-12-22")]

        for now in [at("2026-12-18", 16), at("2026-12-19", 9), at("2026-12-20", 23, 59)] {
            XCTAssertEqual(SchoolDay.shown(now: now, plans: family), monday)
        }
    }

    func testABreakIsExplained() {
        let shown = SchoolDay.shown(now: at("2026-12-23", 9), plans: [plan("2026-12-22", "2027-01-04")])

        XCTAssertEqual(shown, .init(date: at("2027-01-04"), note: "Do 3 stycznia nie ma lekcji w planie."))
    }

    func testABreakIsNotClaimedForAChildWhosePlanFailed() {
        let unknown: (Date) -> DayPlan = { $0 < self.at("2026-12-24") ? .known([]) : .unavailable("x") }

        let shown = SchoolDay.shown(now: at("2026-12-23", 9), plans: [plan("2026-12-22", "2027-01-04"), unknown])

        XCTAssertEqual(shown, .init(date: at("2027-01-04")))
    }

    func testAnEmptyPlanAheadStaysOnTodayAndSaysSo() {
        let shown = SchoolDay.shown(now: at("2026-06-29", 9), plans: [plan(), plan()])

        XCTAssertEqual(shown.date, at("2026-06-29"))
        XCTAssertEqual(shown.note, "W planie na najbliższe tygodnie nie ma lekcji.")
    }

    func testAPlanStillOnItsWayHoldsTheDayButAFailedOneDoesNot() {
        let friday = at("2026-12-18", 16), ready = plan("2026-12-18", "2026-12-21")
        func nextWeek(_ answer: DayPlan) -> (Date) -> DayPlan {
            { $0 < self.at("2026-12-21") ? .known([]) : answer }
        }

        XCTAssertEqual(SchoolDay.shown(now: friday, plans: [ready, nextWeek(.checking)]), .init(date: at("2026-12-18")))
        XCTAssertEqual(SchoolDay.shown(now: friday, plans: [ready, nextWeek(.unavailable("x"))]), .init(date: at("2026-12-21")))
        XCTAssertEqual(SchoolDay.shown(now: friday, plans: [nextWeek(.unavailable("x"))]).note,
                       "Nie udało się pobrać planu na kolejne dni.")
        // Nothing fetched at all: the cards say it, "nie ma lekcji" would be a lie.
        XCTAssertEqual(SchoolDay.shown(now: friday, plans: [{ _ in .unavailable("x") }]), .init(date: at("2026-12-18")))
    }

    func testDayTitles() {
        let friday = at("2026-12-18", 16)
        XCTAssertEqual(SchoolDay.title(of: at("2026-12-18"), now: friday), "Dziś")
        XCTAssertEqual(SchoolDay.title(of: at("2026-12-19"), now: friday), "Jutro")
        XCTAssertEqual(SchoolDay.title(of: at("2026-12-21"), now: friday), "W poniedziałek")
        XCTAssertEqual(SchoolDay.title(of: at("2026-12-22"), now: friday), "We wtorek")
        XCTAssertEqual(SchoolDay.title(of: at("2027-01-04"), now: friday), "4 stycznia")
    }

    // MARK: - What is unusual

    func testATestStandsNextToItsLesson() {
        // Arrange
        let entries = [
            entry(1, "Matematyka", "08:00", "08:45"),
            entry(2, "Przyroda", "08:55", "09:40", cancelled: true),
            entry(3, "Język polski", "09:50", "10:35", teacher: "Katarzyna Dąbrowska", substitution: true, instead: "Historia"),
        ]
        let events = [
            event(1, "2026-12-18", "ułamki zwykłe", category: "Sprawdzian", subject: "Matematyka"),
            event(2, "2026-12-18", "Zebranie z rodzicami", category: "Inne", time: "17:30:00"),
        ]

        // Act
        let notes = DayNote.all(entries: entries, events: events)

        // Assert
        XCTAssertEqual(notes.map(\.title), [
            "Sprawdzian, Matematyka", "Odwołana: Przyroda", "Zastępstwo: Język polski", "Zebranie z rodzicami"])
        XCTAssertEqual(notes.map(\.detail), [
            "1. lekcja: ułamki zwykłe", "2. lekcja, 8:55", "3. lekcja, Katarzyna Dąbrowska, było: Historia", "17:30"])
        XCTAssertEqual(notes.map(\.kind), [.test, .cancelled, .substitution, .event])
        XCTAssertEqual(notes.map(\.eventID), [1, nil, nil, 2])
    }

    func testAnEntryDoesNotSayTheSameTwice() {
        let quiz = event(1, "2026-12-18", "Kartkówka: Present Perfect", category: "kartkówka", subject: "Język angielski")
        let trip = event(2, "2026-12-18", "Zbiórka przed szkołą", category: "Wycieczka", time: "08:15:00")

        XCTAssertEqual(quiz.detail(lessonNo: 6), "6. lekcja: Present Perfect")
        XCTAssertEqual(quiz.detail(lessonNo: nil), "Present Perfect")
        XCTAssertEqual(trip.detail(lessonNo: nil), "8:15, Zbiórka przed szkołą")
        XCTAssertEqual(event(3, "2026-12-18", "Dzień kolorowy").detail(lessonNo: nil), nil)
    }

    func testAWrittenTestLeavesTheCardAndAnEveningMeetingStays() {
        let entries = [entry(1, "Matematyka", "08:00", "08:45"), entry(7, "Muzyka", "12:45", "13:30")]
        let notes = DayNote.all(entries: entries, events: [
            event(1, "2026-12-18", "ułamki", category: "Sprawdzian", lesson: 1),
            event(2, "2026-12-18", "Zebranie", time: "17:30"),
            event(3, "2026-12-18", "Dzień kolorowy"),
        ])

        XCTAssertEqual(notes.filter { !$0.isOver(at: 9 * 60) }.map(\.eventID), [2, 3])
        XCTAssertEqual(notes.filter { !$0.isOver(at: nil) }.count, 3)
    }

    func testADayCancelledAsAWholeIsNotListedLessonByLesson() {
        let entries = [entry(1, "Matematyka", "08:00", "08:45", cancelled: true),
                       entry(2, "Historia", "08:55", "09:40", cancelled: true)]

        XCTAssertEqual(DayNote.all(entries: entries, events: []), [])
        XCTAssertEqual(DayLessons(all: entries).summary, "Wszystkie lekcje odwołane")
    }

    // MARK: - To read

    private func message(_ id: Int, _ subject: String, _ date: Date?) -> MessageItem {
        MessageItem(id: id, subject: subject, correspondent: "Anna Wiśniewska", sentDate: date,
                    readDateServer: nil, hasAttachments: false)
    }

    private func notice(_ id: String, _ subject: String, _ date: Date?) -> AnnouncementItem {
        AnnouncementItem(id: id, subject: subject, content: "Treść", author: "Sekretariat", date: date, wasReadOnServer: false)
    }

    func testTheSameLetterToBothChildrenIsOneRow() {
        // Arrange
        let sent = at("2026-12-17", 9, 12)
        let items = UnreadItem.merged([
            .init(account: zosia, messages: [message(1, "Wycieczka", sent)], announcements: [notice("a", "Dzień wolny", at("2026-12-18"))]),
            .init(account: stas, messages: [message(9, "Wycieczka", sent), message(8, "Strój na WF", at("2026-12-16"))],
                  announcements: [notice("b", "Dzień wolny", at("2026-12-18"))]),
        ])

        // Assert — newest first, each with the children it went to.
        XCTAssertEqual(items.map(\.title), ["Dzień wolny", "Wycieczka", "Strój na WF"])
        XCTAssertEqual(items.map { FamilyNames.label($0.accounts, of: 2) }, ["Zosia i Staś", "Zosia i Staś", "Staś"])
        XCTAssertEqual(items.map(\.isMessage), [false, true, true])
        XCTAssertEqual(Set(items.map(\.id)).count, 3)
    }

    func testLettersThatOnlyLookAlikeStayApart() {
        let sent = at("2026-12-17", 9, 12)
        let items = UnreadItem.merged([
            .init(account: zosia, messages: [message(1, "Zebranie", sent), message(2, "Zebranie", sent)], announcements: []),
            .init(account: stas, messages: [message(3, "Zebranie", sent.addingTimeInterval(60)), message(4, "Zebranie", nil)],
                  announcements: []),
        ])

        XCTAssertEqual(items.count, 4)
        XCTAssertNil(items[0].date, "wiersz bez daty ma być na górze, nie na końcu")
    }

    func testANoticePostedTwiceStaysTwoRowsForBothChildren() {
        let day = at("2026-12-17")
        let items = UnreadItem.merged([
            .init(account: zosia, messages: [], announcements: [notice("a1", "Obiady", day), notice("a2", "Obiady", day)]),
            .init(account: stas, messages: [], announcements: [notice("b1", "Obiady", day), notice("b2", "Obiady", day)]),
        ])

        XCTAssertEqual(items.map(\.accounts), [[zosia, stas], [zosia, stas]])
    }

    // MARK: - Coming up

    func testUpcomingLeavesOutWhatIsOverAndWhatTheCardsAlreadyShow() {
        // Arrange — Friday afternoon, the cards are already about Monday.
        let trip = event(5, "2026-12-22", "Wycieczka do muzeum")
        let events = [
            event(1, "2026-12-17", "wczoraj"),
            event(2, "2026-12-18", "kartkówka z rana", lesson: 2),
            event(3, "2026-12-18", "Zebranie", time: "17:30"),
            event(4, "2026-12-21", "w poniedziałek"),
            trip,
            event(6, nil, "bez daty"),
        ]

        // Act
        let list = UpcomingEvent.list([(zosia, events), (stas, [event(50, "2026-12-22", trip.content)])],
                                      shownDay: at("2026-12-21"), now: at("2026-12-18", 16))

        // Assert
        XCTAssertEqual(list.map(\.event.id), [3, 5])
        XCTAssertEqual(list.map(\.accounts), [[zosia], [zosia, stas]])
        XCTAssertEqual(UpcomingEvent.when(at("2026-12-18"), now: at("2026-12-18", 16)), "dziś")
    }

    // MARK: - Words

    func testNamesAppearOnlyWithMoreThanOneChild() {
        XCTAssertNil(FamilyNames.label([zosia], of: 1))
        XCTAssertEqual(FamilyNames.label([zosia, stas], of: 2), "Zosia i Staś")
        XCTAssertEqual(FamilyNames.merged([(zosia, "Brak sieci"), (stas, "Brak sieci")], of: 2), "Brak sieci")
        XCTAssertEqual(FamilyNames.merged([(stas, "Brak sieci")], of: 2), "Staś: Brak sieci")
        XCTAssertNil(FamilyNames.merged([], of: 2))
    }

    func testLessonCounts() {
        XCTAssertEqual([1, 2, 5, 12, 22].map(DayLessons.lessonCount),
                       ["1 lekcja", "2 lekcje", "5 lekcji", "12 lekcji", "22 lekcje"])
    }

    // MARK: - Data from the previous version

    func testAPlanSavedBefore140StillOpens() throws {
        let saved = #"{"id":"1","lessonNo":1,"start":"08:00","end":"08:45","subject":"Etyka","isCancelled":false,"isSubstitution":true}"#

        let entry = try JSONDecoder().decode(TimetableEntry.self, from: Data(saved.utf8))

        XCTAssertNil(entry.originalSubject)
        XCTAssertEqual(entry.subject, "Etyka")
    }
}
