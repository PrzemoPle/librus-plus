import XCTest
@testable import MojLibrus

/// The app must not show anything that is not true: what gets fetched and when,
/// and what it says when only part of it (or nothing) came back.
@MainActor
final class SyncTests: XCTestCase {
    private var thisWeek: Date { LibrusDate.weekStart() }
    private var thisWeekKey: String { LibrusDate.ymdString(thisWeek) }

    override func setUp() async throws {
        FakeLibrus.install()
        Cache.clearAll()
    }

    override func tearDown() async throws {
        FakeLibrus.uninstall()
        Cache.clearAll()
        Credentials.clear()
        UserDefaults.standard.removeObject(forKey: BackgroundRefresh.Keys.grades)
    }

    private func session() -> LibrusSession { LibrusSession(credentials: FakeFamily.credentials()) }

    private func repository() -> DataRepository {
        DataRepository(session: session(), account: FakeFamily.zosia)
    }

    // MARK: - What is fetched

    func testLaunchFetchesGradesPlanAndInboxOfEveryChild() async {
        // Arrange
        FakeLibrus.answer("Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Matematyka", cancelled: true)])))
        FakeLibrus.answer("tb Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Historia")])))
        let app = AppState(session: session())

        // Act
        await app.bootstrap()

        // Assert
        for child in ["ta", "tb"] {
            XCTAssertFalse(FakeLibrus.requests(containing: "\(child) Timetables?weekStart=\(thisWeekKey)").isEmpty, child)
            XCTAssertFalse(FakeLibrus.requests(containing: "\(child) AutoLoginToken").isEmpty, child)
            XCTAssertFalse(FakeLibrus.requests(containing: "\(child) Grades").isEmpty, child)
        }
        XCTAssertEqual(app.family.map(\.account), [FakeFamily.zosia, FakeFamily.stas])
        XCTAssertEqual(app.family.map { $0.dayPlan(on: Date()).lessons?.map(\.subject) }, [["Matematyka"], ["Historia"]])
        XCTAssertEqual(app.repository?.account, FakeFamily.zosia)
    }

    func testSwitchingTheChildShowsWhatIsAlreadyHere() async {
        let app = AppState(session: session())
        await app.bootstrap()
        let family = app.family
        FakeLibrus.forgetRequests()

        await app.switchAccount(to: FakeFamily.stas.login)

        XCTAssertEqual(app.repository?.account, FakeFamily.stas)
        XCTAssertEqual(app.family.map(\.isActive), [false, true])
        XCTAssertTrue(zip(app.family, family).allSatisfy { $0 === $1 }, "dane dzieci mają zostać w pamięci")
        XCTAssertEqual(FakeLibrus.requests(containing: "Grades"), [])
    }

    func testThePlanIsFetchedUpToTheNextDayWithLessons() async {
        // Arrange — nothing this week and next, lessons again on Monday in two weeks.
        let monday = LibrusDate.addDays(14, to: thisWeek)
        FakeLibrus.answer("Timetables?weekStart=\(LibrusDate.ymdString(monday))", with: .json(FakeLibrus.timetable(
            on: monday, lessons: [FakeLibrus.lesson(1, "Matematyka")])))
        let repo = repository()

        // Act
        await repo.refreshAll(week: thisWeek)

        // Assert
        let weeks = Set(FakeLibrus.requests(containing: "Timetables").map { String($0.suffix(10)) })
        XCTAssertEqual(weeks, Set([0, 7, 14].map { LibrusDate.ymdString(LibrusDate.addDays($0, to: thisWeek)) }))
        XCTAssertEqual(SchoolDay.next(after: LibrusDate.today, plan: repo.dayPlan(on:)), .found(monday))
    }

    func testABrokenLinkOfTheOtherChildLogsNobodyOutAndRests() async {
        // Arrange — the portal lets us in and refuses only Staś.
        FakeLibrus.answer(loginPage, with: .init(headers: ["Location": "app://librus?code=abc"]))
        FakeLibrus.answer("/oauth2/access_token",
                          with: .json(#"{"access_token":"p2","refresh_token":"r2","expires_in":86400}"#))
        FakeLibrus.answer("/api/v3/SynergiaAccounts/fresh/\(FakeFamily.stas.login)", with: .init(status: 401))
        let app = AppState(session: LibrusSession(credentials: FakeFamily.credentials(stasTokenExpired: true)))

        // Act
        await app.bootstrap()
        await app.refreshFamily()

        // Assert
        XCTAssertEqual(app.phase, .loggedIn)
        XCTAssertNotNil(app.family.first?.lastSync)
        XCTAssertNil(app.family.first?.lastError)
        XCTAssertNotNil(app.family.last?.lastError)
        XCTAssertEqual(FakeLibrus.requests(containing: loginPage).count, 1, "hasło nie może iść przy każdym odświeżeniu")
    }

    // MARK: - From the Pulpit

    func testTappingADayOpensThatChildsPlanOnThatDay() async {
        let app = AppState(session: session())
        await app.bootstrap()
        let day = LibrusDate.addDays(9, to: thisWeek)

        await app.open(.plan(day: day), of: FakeFamily.stas.login, isInBar: true)

        XCTAssertEqual(app.repository?.account, FakeFamily.stas)
        XCTAssertEqual(app.selectedTab, .timetable)
        XCTAssertEqual(app.focusedDay, day)
        XCTAssertEqual(app.timetableWeekStart, LibrusDate.addDays(7, to: thisWeek))
        XCTAssertNil(app.openedFromPulpit)
    }

    func testAScreenOutsideTheBarOpensOnTopOfThePulpit() async {
        let app = AppState(session: session())
        await app.bootstrap()

        await app.open(.event(id: 7), of: FakeFamily.zosia.login, isInBar: false)

        XCTAssertEqual(app.selectedTab, .dashboard)
        XCTAssertEqual(app.openedFromPulpit, .events)
        XCTAssertEqual(app.focusedEventID, 7)
    }

    func testReadingASharedAnnouncementSettlesItForBothChildren() async throws {
        // Arrange
        FakeLibrus.answer("SchoolNotices", with: .json(#"""
        {"SchoolNotices":[{"Id":"n1","Subject":"Dzień wolny","Content":"Treść","CreationDate":"2026-12-01 12:00:00","WasRead":false}]}
        """#))
        let app = AppState(session: session())
        await app.bootstrap()
        let items = UnreadItem.merged(app.family.map(\.unread))
        XCTAssertEqual(items.map(\.accounts), [[FakeFamily.zosia, FakeFamily.stas]])

        // Act
        app.markRead(try XCTUnwrap(items.first))

        // Assert
        XCTAssertEqual(UnreadItem.merged(app.family.map(\.unread)), [])
    }

    func testOpeningOneNewGradeLeavesTheOthersNew() async throws {
        // Arrange
        let repo = repository()
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")])))
        await repo.refreshCore()
        XCTAssertEqual(repo.unseenGrades, [], "pierwsza synchronizacja to nie są nowe oceny")
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5"), (2, "3"), (3, "4+")])))
        await repo.refreshCore()
        XCTAssertEqual(repo.unseenGrades.map(\.id), [3, 2])

        // Act
        repo.markGradeSeen(try XCTUnwrap(repo.unseenGrades.first))

        // Assert
        XCTAssertEqual(repo.unseenGrades.map(\.id), [2])
        XCTAssertEqual(repo.unseenGradeCount, 1)
    }

    // MARK: - No needless requests

    func testMovingBetweenScreensDoesNotRefetch() async {
        let repo = repository()
        await repo.refreshCore()
        await repo.loadTimetable(weekStart: thisWeek)
        FakeLibrus.forgetRequests()

        await repo.refreshCoreIfStale()
        await repo.loadTimetableIfStale(weekStart: thisWeek)

        XCTAssertEqual(FakeLibrus.requests(containing: ""), [])
    }

    // MARK: - "Dziś nie ma lekcji" is a claim

    func testAPlanThatWasNeverFetchedIsNotAFreeDay() async {
        let repo = repository()
        XCTAssertEqual(repo.dayPlan(on: Date()), .checking)

        FakeLibrus.answer("Timetables", with: .broken)
        await repo.loadTimetable(weekStart: thisWeek)
        guard case .unavailable = repo.dayPlan(on: Date()) else {
            return XCTFail("plan nie został pobrany, a aplikacja mówi: \(repo.dayPlan(on: Date()))")
        }

        FakeLibrus.answer("Timetables", with: .json(#"{"Timetable":{}}"#))
        await repo.loadTimetable(weekStart: thisWeek)
        XCTAssertEqual(repo.dayPlan(on: Date()).lessons, [])
    }

    func testAPlanThatCouldNotBeRefreshedStaysWithAWarning() async {
        FakeLibrus.answer("Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Matematyka")])))
        let repo = repository()
        await repo.loadTimetable(weekStart: thisWeek)
        XCTAssertNil(repo.timetableWarning(weekStart: thisWeek))

        FakeLibrus.answer("Timetables", with: .broken)
        await repo.loadTimetable(weekStart: thisWeek)

        XCTAssertEqual(repo.dayPlan(on: Date()).lessons?.map(\.subject), ["Matematyka"])
        XCTAssertNotNil(repo.timetableWarning(weekStart: thisWeek))
    }

    // MARK: - Partial failures

    func testDictionaryOutageKeepsNamesAndWeights() async {
        // Arrange — a complete sync, then a relaunch while two dictionaries are down.
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5"), (2, "3")])))
        await repository().refreshCore()
        FakeLibrus.answer("Subjects", with: .broken)
        FakeLibrus.answer("Grades/Categories", with: .broken)
        let relaunched = repository()

        // Act
        await relaunched.refreshCore()

        // Assert
        XCTAssertEqual(relaunched.subjectGrades.map(\.subjectName), ["Matematyka"])
        XCTAssertEqual(relaunched.subjectGrades.first.flatMap { GradeMath.weightedAverage($0.grades) }, 4)
        XCTAssertNil(relaunched.syncWarning)
    }

    func testGradesThatCannotBeNamedAreReportedNotGuessed() async {
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")])))
        FakeLibrus.answer("Subjects", with: .broken)
        let repo = repository()

        await repo.refreshCore()

        XCTAssertEqual(repo.subjectGrades, [])
        XCTAssertEqual(repo.emptyReason(for: .grades), .failed)
    }

    func testPartialFailureIsNamedAndDoesNotCountAsASync() async throws {
        // Arrange
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")])))
        let repo = repository()
        await repo.refreshCore()
        let complete = try XCTUnwrap(repo.lastSync)

        // Act
        FakeLibrus.answer("Grades", with: .broken)
        await repo.refreshCore()

        // Assert — yesterday's grades stay on screen, but nobody is told they are fresh.
        XCTAssertEqual(repo.subjectGrades.count, 1)
        XCTAssertEqual(repo.lastSync, complete)
        XCTAssertTrue(try XCTUnwrap(repo.syncWarning).contains("oceny"))
        XCTAssertNotNil(repo.problem(with: .grades))
        XCTAssertNil(repo.problem(with: .notes))

        // Act — back to normal.
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")])))
        await repo.refreshCore()

        // Assert
        XCTAssertNil(repo.syncWarning)
        XCTAssertGreaterThan(try XCTUnwrap(repo.lastSync), complete)
    }

    func testAnEmptyListIsOnlyCalledEmptyAfterASync() async {
        let repo = repository()
        XCTAssertEqual(repo.emptyReason(for: .notes), .checking)
        XCTAssertEqual(repo.emptyReason(for: .received), .checking)

        await repo.refreshCore()

        XCTAssertEqual(repo.emptyReason(for: .notes), .known)
    }

    func testAnEntryAtMidnightHasNoHour() async {
        FakeLibrus.answer("HomeWorks", with: .json("""
        {"HomeWorks":[
          {"Id":1,"Date":"2026-12-17","Content":"Zebranie","LessonNo":null,"TimeFrom":"17:30:00"},
          {"Id":2,"Date":"2026-12-18","Content":"Dzień kolorowy","LessonNo":null,"TimeFrom":"00:00:00"}
        ]}
        """))
        let repo = repository()

        await repo.refreshCore()

        XCTAssertEqual(repo.events.map(\.time), ["17:30:00", nil])
    }

    // MARK: - Notifications and badges

    func testAnnouncedGradeKeepsItsBadge() async {
        // Arrange — grade 2 appeared after the first sync.
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")])))
        let session = session()
        let repo = DataRepository(session: session, account: FakeFamily.zosia)
        await repo.refreshCore()
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5"), (2, "3")])))
        await repo.refreshCore()
        XCTAssertEqual(repo.unseenGradeCount, 1)

        let realDelivery = NotificationManager.deliver
        defer { NotificationManager.deliver = realDelivery }
        var announced: [String] = []
        NotificationManager.deliver = { announced.append($0.content.title) }

        // Act
        UserDefaults.standard.set(true, forKey: BackgroundRefresh.Keys.grades)
        await BackgroundRefresh.runGradeCheck(session: session, account: FakeFamily.zosia, label: nil)
        await BackgroundRefresh.runGradeCheck(session: session, account: FakeFamily.zosia, label: nil)

        // Assert — announced once, still new until someone opens the grades.
        XCTAssertEqual(announced, ["Nowa ocena: 3"])
        XCTAssertEqual(repo.unseenGradeCount, 1)
        XCTAssertEqual(SeenStores(account: FakeFamily.zosia.login).gradesToNotify(in: [1, 2]), [])
        repo.markGradesSeen()
        XCTAssertEqual(repo.unseenGradeCount, 0)
    }

    // MARK: - Logging out

    func testCacheStillWorksAfterAWipe() {
        Cache.save([1], as: "proba")
        Cache.clearAll()
        XCTAssertNil(Cache.load([Int].self, from: "proba"))

        Cache.save([2], as: "proba")

        XCTAssertEqual(Cache.load([Int].self, from: "proba"), [2])
    }

    func testASyncInFlightDoesNotBringDataBackAfterLogout() async {
        // Arrange
        FakeLibrus.answer("Grades", with: .json(FakeLibrus.grades([(1, "5")]), delay: 0.5))
        let repo = repository()
        let sync = Task { await repo.refreshCore() }
        while FakeLibrus.requests(containing: "Grades").isEmpty { await Task.yield() }

        // Act
        repo.close()
        DataRepository.clearLocal()
        await sync.value

        // Assert
        XCTAssertEqual(repository().subjectGrades, [])
        XCTAssertNil(repository().lastSync)
    }

    // MARK: - The stored password

    private let loginPage = "/konto-librus/redirect/dru"

    private func expiredSession() -> LibrusSession {
        LibrusSession(credentials: FakeFamily.credentials(portalExpired: true, childTokensExpired: true))
    }

    func testNoConnectionDoesNotResendThePassword() async {
        FakeLibrus.answer("/oauth2/access_token", with: .offline)

        let token = try? await expiredSession().validAccessToken()

        XCTAssertNil(token)
        XCTAssertEqual(FakeLibrus.requests(containing: "/oauth2/access_token").count, 1)
        XCTAssertEqual(FakeLibrus.requests(containing: loginPage), [])
    }

    func testPortalMaintenanceDoesNotResendThePassword() async {
        FakeLibrus.answer("/oauth2/access_token", with: .maintenance)

        let token = try? await expiredSession().validAccessToken()

        XCTAssertNil(token)
        XCTAssertEqual(FakeLibrus.requests(containing: loginPage), [])
    }

    func testARefusedSilentLoginIsNotRepeatedAtOnce() async {
        // Arrange — the refresh token is dead and the portal wants a captcha.
        FakeLibrus.answer("/oauth2/access_token", with: .init(status: 400, body: #"{"error":"invalid_grant"}"#))
        FakeLibrus.answer(loginPage, with: .init(body: #"<form action="/konto-librus/login/action"></form><div data-sitekey="x"></div>"#))
        let session = expiredSession()

        // Act
        for _ in 1...3 { _ = try? await session.validAccessToken() }

        // Assert
        XCTAssertEqual(FakeLibrus.requests(containing: loginPage).count, 1)
    }

    func testNoRequestCanHangForDays() {
        XCTAssertLessThanOrEqual(HTTP.sessionConfiguration().timeoutIntervalForResource, 60)
    }
}

private extension DayPlan {
    /// nil while the plan is unknown.
    var lessons: [TimetableEntry]? {
        if case .known(let entries) = self { return entries }
        return nil
    }
}
