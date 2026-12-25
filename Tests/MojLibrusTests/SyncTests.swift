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

    func testLaunchFetchesThePlanAndTheInbox() async {
        // Arrange
        FakeLibrus.answer("Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Matematyka", cancelled: true)])))
        let app = AppState(session: session())

        // Act
        await app.bootstrap()

        // Assert
        XCTAssertFalse(FakeLibrus.requests(containing: "ta Timetables?weekStart=\(thisWeekKey)").isEmpty)
        XCTAssertFalse(FakeLibrus.requests(containing: "ta AutoLoginToken").isEmpty)
        XCTAssertEqual(app.repository?.todayPlan.lessons?.map(\.isCancelled), [true])
    }

    func testSwitchingTheChildFetchesThatChildsPlan() async {
        let app = AppState(session: session())
        await app.bootstrap()

        await app.switchAccount(to: FakeFamily.stas.login)

        XCTAssertEqual(app.repository?.account, FakeFamily.stas)
        XCTAssertFalse(FakeLibrus.requests(containing: "tb Timetables?weekStart=\(thisWeekKey)").isEmpty)
        XCTAssertFalse(FakeLibrus.requests(containing: "tb Grades").isEmpty)
    }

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
        XCTAssertEqual(repo.todayPlan, .checking)

        FakeLibrus.answer("Timetables", with: .broken)
        await repo.loadTimetable(weekStart: thisWeek)
        guard case .unavailable = repo.todayPlan else {
            return XCTFail("plan nie został pobrany, a aplikacja mówi: \(repo.todayPlan)")
        }

        FakeLibrus.answer("Timetables", with: .json(#"{"Timetable":{}}"#))
        await repo.loadTimetable(weekStart: thisWeek)
        XCTAssertEqual(repo.todayPlan.lessons, [])
    }

    func testAPlanThatCouldNotBeRefreshedStaysWithAWarning() async {
        FakeLibrus.answer("Timetables", with: .json(FakeLibrus.timetable(
            on: LibrusDate.today, lessons: [FakeLibrus.lesson(1, "Matematyka")])))
        let repo = repository()
        await repo.loadTimetable(weekStart: thisWeek)
        XCTAssertNil(repo.timetableWarning(weekStart: thisWeek))

        FakeLibrus.answer("Timetables", with: .broken)
        await repo.loadTimetable(weekStart: thisWeek)

        XCTAssertEqual(repo.todayPlan.lessons?.map(\.subject), ["Matematyka"])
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

        // Act
        UserDefaults.standard.set(true, forKey: BackgroundRefresh.Keys.grades)
        await BackgroundRefresh.runGradeCheck(session: session, account: FakeFamily.zosia, label: nil)

        // Assert — announced once, still new until someone opens the grades.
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

private extension TodayPlan {
    /// nil while the plan is unknown.
    var lessons: [TimetableEntry]? {
        if case .known(let today) = self { return today.all }
        return nil
    }
}
