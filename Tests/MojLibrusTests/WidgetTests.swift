import XCTest
@testable import MojLibrus

/// What the widgets say through the day, and what reaches them.
@MainActor
final class WidgetTests: XCTestCase {
    private let suite = "widget-tests"
    private var isInUse = WidgetRefresher.isInUse

    override func setUp() async throws {
        FakeLibrus.install()
        Cache.clearAll()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        SharedStore.testDefaults = UserDefaults(suiteName: suite)
        isInUse = WidgetRefresher.isInUse
    }

    override func tearDown() async throws {
        FakeLibrus.uninstall()
        Cache.clearAll()
        Credentials.clear()
        SharedStore.testDefaults = nil
        WidgetRefresher.isInUse = isInUse
        for key in [BackgroundRefresh.Keys.grades, BackgroundRefresh.Keys.timetable] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: - Sample days

    private func at(_ text: String) -> Date { LibrusDate.fromISO("\(text):00")! }

    private func lesson(_ no: Int, _ start: String, _ end: String, _ subject: String,
                        cancelled: Bool = false) -> WidgetFeed.Lesson {
        WidgetFeed.Lesson(id: "\(no)", lessonNo: no, start: start, end: end, subject: subject, room: "12",
                          isCancelled: cancelled)
    }

    private func child(_ days: [String: [WidgetFeed.Lesson]], updated: String = "2026-12-15 06:00") -> WidgetFeed.Child {
        WidgetFeed.Child(login: "1111111u", name: "Zosia", days: days.keys.sorted().map {
            WidgetFeed.Day(date: LibrusDate.fromYMD($0)!, lessons: days[$0]!)
        }, updated: at(updated))
    }

    /// Tuesday 15 December 2026, and lessons again on Thursday.
    private var week: WidgetFeed.Child {
        child([
            "2026-12-15": [lesson(1, "08:00", "08:45", "Matematyka"), lesson(2, "08:55", "09:40", "Historia"),
                           lesson(3, "09:50", "10:35", "WF", cancelled: true)],
            "2026-12-16": [],
            "2026-12-17": [lesson(2, "08:55", "09:40", "Biologia")],
            "2026-12-18": [],
        ])
    }

    private func subjects(_ moment: WidgetMoment) -> [String] {
        guard case .lessons(let lessons, _) = moment.content else { return [] }
        return lessons.map(\.subject)
    }

    // MARK: - The day as it passes

    func testTheWidgetFollowsTheDay() {
        let morning = WidgetMoment(child: week, at: at("2026-12-15 07:00"))
        let secondLesson = WidgetMoment(child: week, at: at("2026-12-15 09:00"))
        let afterSchool = WidgetMoment(child: week, at: at("2026-12-15 09:40"))
        let nextDay = WidgetMoment(child: week, at: at("2026-12-16 12:00"))
        let thursdayEvening = WidgetMoment(child: week, at: at("2026-12-17 20:00"))

        XCTAssertEqual([morning.title, morning.hours, morning.line], ["Dziś", "8:00–9:40", "Zosia: 8:00 Matematyka"])
        XCTAssertEqual(subjects(morning), ["Matematyka", "Historia", "WF"])
        XCTAssertEqual([secondLesson.title, secondLesson.hours, secondLesson.line], ["Dziś", "do 9:40", "Zosia: do 9:40"])
        XCTAssertEqual(subjects(secondLesson), ["Historia", "WF"])
        // The cancelled last lesson does not keep the day going.
        XCTAssertEqual([afterSchool.title, afterSchool.hours], ["Czwartek", "8:55–9:40"])
        XCTAssertEqual([nextDay.title, nextDay.line], ["Jutro", "Zosia: jutro od 8:55"])
        XCTAssertEqual([thursdayEvening.title, thursdayEvening.message], ["Bez lekcji", "Nie ma lekcji do 18 grudnia"])
    }

    func testOnlyTheLessonUnderWayIsMarked() {
        let moment = WidgetMoment(child: week, at: at("2026-12-15 09:00"))
        let lessons = week.days[0].lessons

        XCTAssertEqual(lessons.map(moment.isOngoing), [false, true, false])
        XCTAssertEqual(lessons[1].spoken(isOngoing: true), "Historia, trwa teraz, sala 12")
        XCTAssertEqual(lessons[2].spoken(isOngoing: false), "WF, 9:50, odwołana")
        XCTAssertFalse(WidgetMoment(child: week, at: at("2026-12-15 10:00")).isOngoing(lessons[2]))
    }

    func testADayCancelledAsAWholeSaysSoUntilItWouldHaveEnded() {
        let day = child(["2026-12-15": [lesson(1, "08:00", "08:45", "Matematyka", cancelled: true)]])

        XCTAssertEqual(WidgetMoment(child: day, at: at("2026-12-15 08:30")).line, "Zosia: lekcje odwołane")
        XCTAssertEqual(WidgetMoment(child: day, at: at("2026-12-15 08:45")).message, "Lekcje skończone")
    }

    func testTheWidgetDoesNotClaimWhatItDoesNotKnow() {
        let afterThePlan = WidgetMoment(child: week, at: at("2026-12-19 08:00"))
        let noChild = WidgetMoment(child: nil, at: at("2026-12-15 08:00"))

        XCTAssertEqual(afterThePlan.content, .unknown)
        XCTAssertEqual(afterThePlan.outdatedText, "Stan z 15 grudnia")
        XCTAssertEqual(noChild.message, "Otwórz Dzienniczek, żeby pobrać plan")
        XCTAssertNil(noChild.link)
    }

    func testTheTimelineChangesExactlyWhenTheWidgetDoes() {
        let timeline = WidgetMoment.timeline(of: week, from: at("2026-12-15 08:10"))

        XCTAssertEqual(timeline.map(\.date), timeline.map(\.date).sorted())
        XCTAssertEqual(timeline.first?.date, at("2026-12-15 08:10"))
        for moment in ["2026-12-15 08:45", "2026-12-15 08:55", "2026-12-15 09:40", "2026-12-16 00:00",
                       "2026-12-16 06:00", "2026-12-17 08:55", "2026-12-19 00:00"] {
            XCTAssertTrue(timeline.contains { $0.date == at(moment) }, moment)
        }
        // Whatever minute it is, the entry on display says what a fresh one would.
        var minute = at("2026-12-15 08:10")
        while minute < at("2026-12-19 02:00") {
            let shown = timeline.last { $0.date <= minute }!, fresh = WidgetMoment(child: week, at: minute)
            XCTAssertEqual([shown.title, shown.hours, shown.line, shown.outdatedText],
                           [fresh.title, fresh.hours, fresh.line, fresh.outdatedText], "\(minute)")
            XCTAssertEqual(subjects(shown), subjects(fresh), "\(minute)")
            minute = minute.addingTimeInterval(5 * 60)
        }
    }

    // MARK: - From the app to the widget

    func testAPlanReachesOnlyAsFarAsTheWeeksOnThePhone() {
        let monday = LibrusDate.fromYMD("2026-12-14")!, thursday = LibrusDate.fromYMD("2026-12-17")!
        let weeks: [String: [TimetableDay]] = ["2026-12-14": [], "2026-12-21": [], "2027-01-04": []]

        XCTAssertEqual(WidgetFeed.Day.upcoming(in: weeks, from: thursday).map(\.date),
                       (3..<14).map { LibrusDate.addDays($0, to: monday) })
        XCTAssertEqual(WidgetFeed.Day.upcoming(in: ["2026-12-21": []], from: thursday), [])
    }

    func testABackgroundRefreshKeepsTheWeeksItDidNotAskAbout() {
        var feed = WidgetFeed()
        feed.link([("a", "Zosia")], selected: "a")
        let days = (0..<21).map { WidgetFeed.Day(date: LibrusDate.addDays($0, to: LibrusDate.today), lessons: []) }

        feed.update("a", days: days, updated: nil)
        feed.update("a", days: Array(days.prefix(14)), updated: nil)
        XCTAssertEqual(feed.child("a")?.days.count, 21)

        // A gap in between: nobody knows what is there.
        feed.update("a", days: Array(days.prefix(5)), updated: nil)
        feed.update("a", days: Array(days.prefix(3)), updated: nil)
        XCTAssertEqual(feed.child("a")?.days.count, 21)
        feed.link([("a", "Zosia"), ("b", "Staś")], selected: "b")
        feed.update("c", days: days, updated: nil)
        XCTAssertEqual(feed.children.map(\.login), ["a", "b"])
        XCTAssertEqual(feed.child(nil)?.login, "b")
        XCTAssertNil(feed.child("c"))
    }

    func testEveryChildReachesTheWidgetAndLoggingOutClearsIt() async {
        // Arrange
        for (child, subject) in [("ta", "Matematyka"), ("tb", "Historia")] {
            FakeLibrus.answer("\(child) Timetables", with: .json(FakeLibrus.timetable(
                on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, subject)])))
        }
        let app = AppState(session: LibrusSession(credentials: FakeFamily.credentials()))

        // Act, Assert
        await app.bootstrap()
        let feed = SharedStore.load()
        XCTAssertEqual(feed.children.map(\.name), ["Zosia", "Staś"])
        XCTAssertEqual(feed.children.map { $0.days.first?.lessons.map(\.subject) }, [["Matematyka"], ["Historia"]])
        XCTAssertEqual(feed.selected, FakeFamily.zosia.login)
        XCTAssertTrue(feed.children.allSatisfy { $0.updated != nil })

        await app.switchAccount(to: FakeFamily.stas.login)
        XCTAssertEqual(SharedStore.load().child(nil)?.name, "Staś")

        let repo = app.repository
        await app.logOut()
        repo?.publishToWidget()
        XCTAssertEqual(SharedStore.load(), WidgetFeed())
    }

    func testThePlanOfAnOlderBuildIsShownUntilTheAppIsOpened() throws {
        // Arrange — what 1.6.0 left behind.
        struct Old: Encodable {
            struct Day: Encodable { let date: Date; let lessons: [Lesson] }
            struct Lesson: Encodable {
                var id = "1", lessonNo = 1, start = "08:00", end = "08:45", subject = "Matematyka", room = "12"
                var isCancelled = false, isSubstitution = false, roomChanged = false
            }
            let days: [Day]
            var updated = Date()
            var student = "Zosia"
        }
        let old = Old(days: [.init(date: LibrusDate.today, lessons: [.init()])])
        SharedStore.testDefaults?.set(try JSONEncoder().encode(old), forKey: "widget.timetable.v1")

        // Act, Assert
        let moment = WidgetMoment(child: SharedStore.load().child(nil), at: LibrusDate.today)
        XCTAssertEqual(moment.name, "Zosia")
        XCTAssertEqual(subjects(moment), ["Matematyka"])
        XCTAssertNil(moment.link)

        SharedStore.update { $0.link([("a", "Zosia")], selected: "a") }
        XCTAssertNil(SharedStore.testDefaults?.data(forKey: "widget.timetable.v1"))
    }

    // MARK: - From the widget to the app

    func testATapOpensThePlanOfThatChildOnThatDay() throws {
        let day = LibrusDate.fromYMD("2026-12-17")!
        let shown = try XCTUnwrap(WidgetMoment(child: week, at: at("2026-12-16 12:00")).link)
        let empty = try XCTUnwrap(WidgetMoment(child: week, at: at("2026-12-19 12:00")).link)

        XCTAssertEqual(NotificationRoute(url: shown), NotificationRoute(child: "1111111u", target: .plan(day: day)))
        XCTAssertEqual(NotificationRoute(url: empty), NotificationRoute(child: "1111111u", target: .list(.timetable)))
        for other in ["https://plan?child=1", "dzienniczek://plan", "dzienniczek://oceny?child=1"] {
            XCTAssertNil(NotificationRoute(url: try XCTUnwrap(URL(string: other))), other)
        }
    }

    // MARK: - In the background

    func testABackgroundRunBringsAFreshPlanWithoutAnyNotifications() async {
        // Arrange
        SharedStore.update {
            $0.link([(FakeFamily.zosia.login, "Zosia"), (FakeFamily.stas.login, "Staś")], selected: nil)
        }
        FakeLibrus.answer("Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Matematyka")])))
        let session = LibrusSession(credentials: FakeFamily.credentials())

        // Act, Assert
        await BackgroundRefresh.runAllChecks(session: session)
        XCTAssertEqual(FakeLibrus.requests(containing: "Timetables"), [])

        await BackgroundRefresh.runAllChecks(session: session, feedsWidgets: true)
        let feed = SharedStore.load()
        XCTAssertEqual(feed.children.map { $0.days.first?.lessons.map(\.subject) }, [["Matematyka"], ["Matematyka"]])
        XCTAssertTrue(feed.children.allSatisfy { $0.days.count > 7 && $0.updated != nil })
        XCTAssertEqual(FakeLibrus.requests(containing: "Grades"), [])
    }

    func testTheBackgroundRunIsNeededForAWidgetOrANotification() async {
        WidgetRefresher.isInUse = { false }
        let neither = await BackgroundRefresh.isNeeded
        WidgetRefresher.isInUse = { true }
        let widget = await BackgroundRefresh.isNeeded
        WidgetRefresher.isInUse = { false }
        UserDefaults.standard.set(true, forKey: BackgroundRefresh.Keys.grades)
        let notification = await BackgroundRefresh.isNeeded

        XCTAssertEqual([neither, widget, notification], [false, true, true])
    }
}
