import XCTest
@testable import MojLibrus

/// The preview on made-up data: it shows every screen of the app, asks nobody, and
/// leaves nothing behind.
@MainActor
final class DemoTests: XCTestCase {
    private let suite = "demo-tests"

    override func setUp() async throws {
        FakeLibrus.install()
        Demo.stop()
        Cache.clearAll()
        Credentials.clear()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        SharedStore.testDefaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        Demo.stop()
        FakeLibrus.uninstall()
        Cache.clearAll()
        Credentials.clear()
        SharedStore.testDefaults = nil
    }

    /// The app as a parent sees it after tapping "Zobacz przykładowe dane".
    private func preview() async -> AppState {
        let app = AppState(session: LibrusSession(credentials: nil))
        await app.bootstrap()
        await app.openDemo()
        return app
    }

    private func at(_ text: String) -> Date { LibrusDate.fromISO("\(text):00")! }

    // MARK: - What there is to see

    func testEveryScreenHasSomethingToShow() async {
        let app = await preview()

        XCTAssertEqual(app.phase, .loggedIn)
        XCTAssertTrue(app.isDemo)
        XCTAssertEqual(app.accounts.map(\.shortName), ["Zosia", "Staś"])
        for repo in app.family {
            let child = repo.account.shortName
            XCTAssertEqual(repo.staleSections, [], child)
            XCTAssertNil(repo.lastError, child)
            XCTAssertNil(repo.messagesError, child)
            XCTAssertFalse(repo.sentMessagesFailed, child)
            XCTAssertEqual(repo.timetableErrors, [:], child)

            XCTAssertNotNil(repo.schoolYear.className, child)
            XCTAssertNotNil(repo.schoolYear.tutor, child)
            XCTAssertEqual(repo.currentSemester, 1, child)
            XCTAssertEqual(repo.bellSchedule.count, DemoSchool.bells.count, child)
            XCTAssertGreaterThan(repo.subjectGrades.count, 5, child)
            XCTAssertGreaterThan(repo.attendanceSummary.present, 100, child)
            XCTAssertGreaterThan(repo.attendanceSummary.absentExcused, 0, child)
            XCTAssertGreaterThan(repo.attendanceSummary.belated, 0, child)
            XCTAssertEqual(repo.announcements.count, 3, child)
            XCTAssertGreaterThan(repo.events.count, 3, child)
            XCTAssertGreaterThan(repo.notes.count, 0, child)
            XCTAssertGreaterThan(repo.messagesInbox.count, 2, child)
            XCTAssertGreaterThan(repo.messagesSent.count, 0, child)
            XCTAssertFalse(repo.timetableWeeks.values.joined().flatMap(\.entries).isEmpty, child)
        }
    }

    func testNamesAndNumbersAreJoinedLikeRealOnes() async throws {
        let app = await preview()
        let zosia = try XCTUnwrap(app.family.first)

        let maths = try XCTUnwrap(zosia.subjectGrades.first { $0.subjectName == "Matematyka" })
        let test = try XCTUnwrap(maths.grades.first { $0.comment == "Ułamki zwykłe i dziesiętne" })
        XCTAssertEqual(test.categoryName, "Sprawdzian")
        XCTAssertEqual(test.teacherName, "Piotr Zieliński")
        XCTAssertEqual(test.weight, 5)
        XCTAssertNotNil(maths.average(.all, current: 1))
        XCTAssertTrue(maths.grades.contains { $0.kind == .semesterProposed })

        let event = try XCTUnwrap(zosia.events.first { $0.content.hasPrefix("Present Perfect") })
        XCTAssertEqual(event.category, "Kartkówka")
        XCTAssertEqual(event.subject, "Język angielski")
        XCTAssertEqual(event.teacher, "Olga Mazur")
        XCTAssertNotNil(event.lessonNo)
        XCTAssertFalse(zosia.attendanceItems.contains { $0.subjectName == nil })
        XCTAssertFalse(zosia.notes.isEmpty)
    }

    func testTheChildrenAreTwoDifferentChildren() async throws {
        let app = await preview()
        let (zosia, stas) = (app.family[0], app.family[1])

        XCTAssertNotEqual(zosia.studentName, stas.studentName)
        XCTAssertNotEqual(zosia.schoolYear.className, stas.schoolYear.className)
        XCTAssertNotEqual(zosia.subjectGrades.map(\.subjectName), stas.subjectGrades.map(\.subjectName))
        XCTAssertTrue(Set(zosia.messagesInbox.map(\.id)).isDisjoint(with: stas.messagesInbox.map(\.id)))

        await app.switchAccount(to: stas.account.login)
        XCTAssertEqual(app.repository?.account.shortName, "Staś")
    }

    func testAFewGradesAreNew() async {
        let app = await preview()
        for repo in app.family {
            let all = repo.subjectGrades.flatMap(\.grades).count
            XCTAssertGreaterThan(repo.unseenGradeCount, 0)
            XCTAssertLessThanOrEqual(repo.unseenGradeCount, all / 4)
        }
    }

    func testOneLetterToBothChildrenIsOneRow() async throws {
        let app = await preview()
        let unread = UnreadItem.merged(app.family.map(\.unread))
        let shared = unread.filter { $0.accounts.count == 2 && $0.isMessage }
        XCTAssertEqual(shared.map(\.title), ["Zgoda na wyjście do teatru"])
    }

    /// The nearest day with lessons ahead always has something out of the ordinary.
    func testThePlanHoldsWheneverThePreviewIsOpened() throws {
        for day in 0..<14 {
            for hour in ["06:30", "12:00", "21:00"] {
                let now = LibrusDate.addDays(day, to: at("2026-12-21 \(hour)"))
                let moment = LibrusDate.calendar.date(
                    bySettingHour: Int(hour.prefix(2))!, minute: 30, second: 0, of: now) ?? now
                let school = DemoSchool(openedAt: moment)
                let date = LibrusDate.ymdString(school.nearest)
                XCTAssertGreaterThanOrEqual(school.nearest, LibrusDate.calendar.startOfDay(for: moment))
                for child in school.children {
                    let week = LibrusDate.ymdString(LibrusDate.weekStart(of: school.nearest))
                    let answer = try XCTUnwrap(school.records(at: "Timetables", query: "weekStart=\(week)", of: child))
                    let days = try XCTUnwrap(answer["Timetable"] as? [String: Any])
                    XCTAssertEqual(days.count, 7)
                    let lessons = try XCTUnwrap(days[date] as? [[[String: Any]]]).joined()
                    XCTAssertGreaterThan(lessons.count, 3, "\(moment) \(child.firstName)")
                    XCTAssertTrue(lessons.contains {
                        $0["IsCanceled"] as? Bool == true || $0["IsSubstitutionClass"] as? Bool == true
                    }, "\(moment) \(child.firstName)")
                }
            }
        }
    }

    // MARK: - Messages

    func testALetterOpensWithItsAttachment() async throws {
        let app = await preview()
        let repo = try XCTUnwrap(app.repository)
        let letter = try XCTUnwrap(repo.messagesInbox.first { $0.hasAttachments })

        let content = try await repo.fetchContent(of: letter, in: .received)
        let attachment = try XCTUnwrap(content.attachments.first)
        let file = try await repo.fetchFile(of: attachment)

        XCTAssertTrue(content.text.contains("wyjście do teatru"), content.text)
        XCTAssertEqual(attachment.name, "Zgoda na wyjście.pdf")
        XCTAssertEqual(String(decoding: try Data(contentsOf: file).prefix(4), as: UTF8.self), "%PDF")
        XCTAssertTrue(file.path.contains(Demo.folder.lastPathComponent), file.path)
    }

    func testOlderLettersAreOneTapAway() async throws {
        let app = await preview()
        let repo = try XCTUnwrap(app.repository)
        let first = repo.messages(in: .received).count

        await repo.loadOlderMessages(in: .received)

        XCTAssertGreaterThan(repo.messages(in: .received).count, first)
        XCTAssertNil(repo.olderMessagesErrors[.received])
    }

    func testAMessageWrittenInThePreviewIsKeptInIt() async throws {
        // Arrange
        let app = await preview()
        let (zosia, stas) = (app.family[0], app.family[1])
        let categories = await zosia.loadRecipientCategories()
        let teachers = try XCTUnwrap(categories.categories.first)
        let people = await zosia.loadRecipients(in: teachers)
        let teacher = try XCTUnwrap(people.list?.people.first { $0.name.contains("Zieliński") })

        // Act
        let problem = await zosia.sendMessage(
            to: [teacher.id], subject: "Pytanie & prośba <pilne>", body: "Dzień dobry,\n100% + 1?", category: teachers)
        await zosia.loadMessages()
        await stas.loadMessages()

        // Assert
        XCTAssertNil(problem)
        let sent = try XCTUnwrap(zosia.messagesSent.first)
        XCTAssertEqual(sent.subject, "Pytanie & prośba <pilne>")
        XCTAssertEqual(sent.correspondent, "Zieliński Piotr")
        let content = try await zosia.fetchContent(of: sent, in: .sent)
        XCTAssertEqual(content.text, "Dzień dobry,\n100% + 1?")
        XCTAssertFalse(stas.messagesSent.contains { $0.subject == sent.subject })
        XCTAssertEqual(FakeLibrus.requests(containing: ""), [], "nic nie wychodzi z telefonu")
    }

    // MARK: - Nothing else is touched

    func testThePreviewKeepsToItself() async throws {
        // Arrange: what the phone had before
        Cache.save(["prawdziwe"], as: "probka")
        SharedStore.update { $0.link([("1111111u", "Ala")], selected: "1111111u") }
        let widgets = SharedStore.load()

        // Act
        let app = await preview()
        let repo = try XCTUnwrap(app.repository)
        XCTAssertNil(Cache.load([String].self, from: "probka"), "w podglądzie widać tylko przykładowe dane")
        repo.markGradesSeen()
        repo.keepDraft(MessageDraft(subject: "Szkic", text: "Treść"), for: .newMessage)
        await app.switchAccount(to: app.accounts[1].login)
        let isStoredDuringPreview = Credentials.load() != nil
        app.closeDemo()
        repo.markGradesSeen()

        // Assert
        XCTAssertFalse(isStoredDuringPreview)
        XCTAssertNil(Credentials.load())
        XCTAssertEqual(Cache.load([String].self, from: "probka"), ["prawdziwe"])
        XCTAssertFalse(SeenStores(account: DemoChild.zosia.login).grades.hasBaseline)
        XCTAssertEqual(SharedStore.load(), widgets)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Demo.folder.path))
        XCTAssertEqual(FakeLibrus.requests(containing: ""), [])
    }

    func testClosingLeadsBackToARealLogin() async {
        let app = await preview()
        app.selectedTab = .grades

        app.closeDemo()

        XCTAssertEqual(app.phase, .loggedOut)
        XCTAssertFalse(app.isDemo)
        XCTAssertNil(app.repository)
        XCTAssertTrue(app.family.isEmpty)
        XCTAssertTrue(app.accounts.isEmpty)
        XCTAssertNil(app.portalLogin)
        XCTAssertNil(app.loginError)
        XCTAssertEqual(app.selectedTab, .dashboard)
        let isLoggedIn = await app.session.isLoggedIn
        XCTAssertFalse(isLoggedIn)
        XCTAssertTrue(HTTP.sessionConfiguration().protocolClasses?.first == FakeLibrus.self)
    }

    func testLoggingOutOfThePreviewOnlyClosesIt() async {
        Cache.save(["prawdziwe"], as: "probka")
        let app = await preview()
        await app.logOut()
        XCTAssertEqual(app.phase, .loggedOut)
        XCTAssertFalse(app.isDemo)
        XCTAssertEqual(Cache.load([String].self, from: "probka"), ["prawdziwe"])
    }

    func testAParentWhoIsLoggedInHasNoPreview() async {
        let app = AppState(session: LibrusSession(credentials: FakeFamily.credentials()))
        await app.bootstrap()
        await app.openDemo()
        XCTAssertFalse(app.isDemo)
        XCTAssertFalse(Demo.isOn)
        XCTAssertEqual(app.accounts.map(\.login), [FakeFamily.zosia.login, FakeFamily.stas.login])
    }

    /// A request still on its way when the preview closes must not reach Librus.
    func testAPreviewConnectionNeverTurnsIntoARealOne() async {
        let session = Demo.start()
        let api = LibrusAPI(session: session, account: DemoChild.zosia.login)
        let before = await api.grades().value
        Demo.stop()
        let after = await api.grades().value

        XCTAssertNotNil(before)
        XCTAssertNil(after)
        XCTAssertEqual(FakeLibrus.requests(containing: ""), [])
    }

    func testNobodyIsNotifiedAboutMadeUpChildren() async {
        for key in [BackgroundRefresh.Keys.grades, BackgroundRefresh.Keys.timetable, BackgroundRefresh.Keys.messages] {
            UserDefaults.standard.set(true, forKey: key)
        }
        defer {
            for key in [BackgroundRefresh.Keys.grades, BackgroundRefresh.Keys.timetable, BackgroundRefresh.Keys.messages] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let session = Demo.start()
        let seen = SeenStores(account: DemoChild.zosia.login)

        await BackgroundRefresh.runAllChecks(session: session, feedsWidgets: true)

        XCTAssertFalse(seen.notifiedGrades.hasBaseline)
        XCTAssertFalse(seen.messageIDs.hasBaseline)
        XCTAssertTrue(SharedStore.load().children.isEmpty)
    }
}
