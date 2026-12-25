import XCTest
@testable import MojLibrus

/// Messages from the inbox to the screen and back: opening, attachments, writing, and
/// where a tapped notification leads.
@MainActor
final class MessagesFlowTests: XCTestCase {
    override func setUp() async throws {
        FakeLibrus.install()
        FakeSynergia.open()
        DataRepository.clearLocal()
    }

    override func tearDown() async throws {
        FakeLibrus.uninstall()
        DataRepository.clearLocal()
        Credentials.clear()
    }

    private func session() -> LibrusSession { LibrusSession(credentials: FakeFamily.credentials()) }

    /// A new one is what the next launch of the app sees.
    private func repository() -> DataRepository {
        DataRepository(session: session(), account: FakeFamily.zosia)
    }

    private func message(_ id: Int, hasAttachments: Bool = false) -> MessageItem {
        MessageItem(id: id, subject: "Temat \(id)", correspondent: "Anna Nowak", sentDate: nil,
                    readDateServer: nil, hasAttachments: hasAttachments, body: nil)
    }

    private func failure(_ work: () async throws -> some Any) async -> APIError? {
        do {
            _ = try await work()
            return nil
        } catch {
            return error as? APIError
        }
    }

    // MARK: - Opening

    func testAnOpenedMessageOpensAgainWithoutInternet() async throws {
        // Arrange
        FakeLibrus.answer(FakeSynergia.message(7), with: FakeSynergia.page("Zebranie o 17:30"))
        _ = try await repository().fetchContent(of: message(7), in: .received)
        FakeLibrus.answer(FakeSynergia.message(7), with: .offline)

        // Act
        let kept = try XCTUnwrap(repository().openedContent(of: message(7), in: .received))

        // Assert
        XCTAssertEqual(kept.text, "Zebranie o 17:30")
        XCTAssertEqual(kept.senderLoginId, "12")
        XCTAssertTrue(kept.isComplete(for: message(7), in: .received))
        XCTAssertFalse(kept.isComplete(for: message(7, hasAttachments: true), in: .received), "brakuje załącznika z listy")
        XCTAssertFalse(kept.isComplete(for: message(7), in: .sent), "potwierdzenia odczytu się zmieniają")
        XCTAssertNil(repository().openedContent(of: message(7), in: .sent))
    }

    func testOneChildsMessagesStayApartFromTheOthers() async throws {
        FakeLibrus.answer(FakeSynergia.message(7), with: FakeSynergia.page("Treść"))
        _ = try await repository().fetchContent(of: message(7), in: .received)

        let stas = DataRepository(session: session(), account: FakeFamily.stas)

        XCTAssertNil(stas.openedContent(of: message(7), in: .received))
    }

    func testARefusalOpensOneNewSessionAndIsNeverKept() async {
        // Arrange
        let repo = repository()
        await repo.loadMessages()
        FakeLibrus.answer(FakeSynergia.message(7), with: .init(body: "<h2>Brak dostępu</h2>"))
        FakeLibrus.forgetRequests()

        // Act
        let error = await failure { try await repo.fetchContent(of: message(7), in: .received) }

        // Assert
        XCTAssertNotNil(error)
        XCTAssertEqual(FakeLibrus.requests(containing: FakeSynergia.message(7)).count, 2)
        XCTAssertEqual(FakeLibrus.requests(containing: "AutoLoginToken").count, 1)
        XCTAssertNil(repo.openedContent(of: message(7), in: .received))
    }

    func testOnlyTheLatestMessagesAreKept() {
        var opened = OpenedMessages()
        for id in 1...(OpenedMessages.limit + 5) { opened.keep(.init(text: "\(id)"), of: id, in: .received) }

        XCTAssertNil(opened.content(of: 5, in: .received))
        XCTAssertEqual(opened.content(of: 6, in: .received)?.text, "6")
    }

    // MARK: - Older pages

    private func form(page: Int) -> String {
        "\(FakeSynergia.inbox) numer_strony105=\(page)&porcjowanie_pojemnik105=105"
    }

    func testOlderPagesFollowTheNewestOne() async {
        // Arrange
        FakeLibrus.answer(FakeSynergia.inbox, with: FakeSynergia.list([13, 12], page: "1 z 2"))
        FakeLibrus.answer(form(page: 0), with: FakeSynergia.list([14, 13, 12], page: "1 z 2"))
        FakeLibrus.answer(form(page: 1), with: FakeSynergia.list([12, 11, 10], page: "2 z 2"))
        let repo = repository()
        await repo.loadMessages()
        XCTAssertEqual(repo.olderMessages[.received]?.hasMore, true)

        // Act
        await repo.loadOlderMessages(in: .received)

        // Assert
        XCTAssertEqual(repo.messages(in: .received).map(\.id), [13, 12, 11, 10])
        XCTAssertEqual(repo.olderMessages[.received]?.hasMore, false)
        XCTAssertEqual(repo.messagesInbox.map(\.id), [13, 12], "do liczenia nieprzeczytanych idzie tylko pierwsza strona")

        // Synergia stays on the last page opened, so the newest is now asked for by number.
        await repo.loadMessages()
        XCTAssertEqual(repo.messages(in: .received).map(\.id), [14, 13, 12, 11, 10])
    }

    func testAnOlderPageThatFailedCanBeAskedForAgain() async {
        FakeLibrus.answer(FakeSynergia.inbox, with: FakeSynergia.list([13, 12], page: "1 z 2"))
        FakeLibrus.answer(form(page: 1), with: .offline)
        let repo = repository()
        await repo.loadMessages()

        await repo.loadOlderMessages(in: .received)

        XCTAssertNotNil(repo.olderMessagesErrors[.received])
        XCTAssertEqual(repo.messages(in: .received).map(\.id), [13, 12])
        FakeLibrus.answer(form(page: 1), with: FakeSynergia.list([11], page: "2 z 2"))
        await repo.loadOlderMessages(in: .received)
        XCTAssertNil(repo.olderMessagesErrors[.received])
        XCTAssertEqual(repo.messages(in: .received).map(\.id), [13, 12, 11])
    }

    // MARK: - Attachments

    private let regulamin = MessagesClient.Attachment(messageId: 7, fileId: 555, name: "regulamin.pdf")
    private let filePage = "/wiadomosci/pobierz_zalacznik/7/555"

    private func pdf() -> FakeLibrus.Answer {
        .init(body: "%PDF-1.4", headers: ["Content-Type": "application/pdf"])
    }

    func testAnAttachmentIsFetchedOnceAndLeavesWithTheLogout() async throws {
        // Arrange
        FakeLibrus.answer(filePage, with: .init(status: 302, headers: ["Location": "https://sandbox.librus.pl/GetFile/abc"]))
        FakeLibrus.answer("/GetFile/abc/get", with: pdf())
        let repo = repository()
        XCTAssertNil(repo.storedFile(of: regulamin))

        // Act
        let file = try await repo.fetchFile(of: regulamin)

        // Assert
        XCTAssertEqual(file.lastPathComponent, "regulamin.pdf")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.4")
        XCTAssertEqual(repository().storedFile(of: regulamin)?.lastPathComponent, "regulamin.pdf")
        DataRepository.clearLocal()
        XCTAssertNil(repository().storedFile(of: regulamin))
    }

    func testTheOlderFileStoreIsAskedUntilTheFileIsReady() async throws {
        FakeLibrus.answer(filePage, with: .init(
            status: 302, headers: ["Location": "https://sandbox.librus.pl/index.php?action=CSTryToDownload&singleUseKey=K1"]))
        FakeLibrus.answer("POST /index.php", with: .json(#"{"status":"ready"}"#))
        FakeLibrus.answer("/index.php?action=CSDownload&singleUseKey=K1", with: pdf())

        let file = try await repository().fetchFile(of: regulamin)

        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.4")
    }

    func testAFileThatIsNotReadyIsNotDownloaded() async {
        FakeLibrus.answer(filePage, with: .init(
            status: 302, headers: ["Location": "https://sandbox.librus.pl/index.php?action=CSTryToDownload&singleUseKey=K1"]))
        FakeLibrus.answer("POST /index.php", with: .json(#"{"status":"expired"}"#))
        FakeLibrus.answer("/index.php?action=CSDownload&singleUseKey=K1", with: pdf())
        let repo = repository()

        let error = await failure { try await repo.fetchFile(of: regulamin) }

        guard case .fileUnavailable? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(FakeLibrus.requests(containing: "CSDownload"), [])
    }

    func testAnAttachmentBehindAnExpiredSessionIsAskedForOnceMore() async {
        // Arrange
        let repo = repository()
        await repo.loadMessages()
        FakeLibrus.answer(filePage, with: .init(status: 302, headers: ["Location": "https://synergia.librus.pl/loguj"]))
        FakeLibrus.forgetRequests()

        // Act
        let error = await failure { try await repo.fetchFile(of: regulamin) }

        // Assert
        guard case .fileUnavailable? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(FakeLibrus.requests(containing: filePage).count, 2)
        XCTAssertEqual(FakeLibrus.requests(containing: "AutoLoginToken").count, 1)
    }

    func testNoOtherServerIsAskedForAChildsFile() async {
        FakeLibrus.answer(filePage, with: .init(status: 302, headers: ["Location": "https://example.com/GetFile/abc"]))
        let repo = repository()

        let error = await failure { try await repo.fetchFile(of: regulamin) }

        XCTAssertNotNil(error)
        XCTAssertEqual(FakeLibrus.requests(containing: "GetFile"), [])
    }

    func testAnErrorPageIsNotSavedAsTheFile() async {
        FakeLibrus.answer(filePage, with: .init(status: 302, headers: ["Location": "https://sandbox.librus.pl/GetFile/abc"]))
        FakeLibrus.answer("/GetFile/abc/get", with: .init(body: "<html>Plik wygasł</html>", headers: ["Content-Type": "text/html"]))
        let repo = repository()

        let error = await failure { try await repo.fetchFile(of: regulamin) }

        guard case .fileUnavailable? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertNil(repo.storedFile(of: regulamin))
    }

    // MARK: - Writing

    private let blankReply = MessageDraft(subject: "RE: Zebranie")

    func testAnUnfinishedReplyWaitsForTheNextLaunch() {
        let writing = MessageWriting(.reply(to: 7), in: repository(), blank: blankReply)
        writing.draft.text = "Będę o 17:30"
        writing.keep()

        let reopened = MessageWriting(.reply(to: 7), in: repository(), blank: blankReply)

        XCTAssertEqual(reopened.draft.text, "Będę o 17:30")
        XCTAssertTrue(reopened.hasContent)
        XCTAssertNil(repository().draft(.reply(to: 8)))
        XCTAssertNil(repository().draft(.newMessage))
    }

    func testAnUntouchedOrEmptiedFormLeavesNoDraft() {
        let repo = repository()
        let writing = MessageWriting(.reply(to: 7), in: repo, blank: blankReply)
        writing.keep()
        XCTAssertNil(repo.draft(.reply(to: 7)))

        writing.draft.text = "Będę"
        writing.keep()
        XCTAssertNotNil(repo.draft(.reply(to: 7)))
        writing.draft.text = ""
        writing.keep()
        XCTAssertNil(repo.draft(.reply(to: 7)))
    }

    func testADraftThrownAwayDoesNotComeBack() {
        let repo = repository()
        let writing = MessageWriting(.newMessage, in: repo)
        writing.draft.text = "Dzień dobry"
        writing.keep()

        writing.discard()
        writing.keep() // the form is just going away

        XCTAssertNil(repo.draft(.newMessage))
    }

    func testASentMessageLeavesNoDraft() async throws {
        // Arrange
        FakeLibrus.answer("POST \(FakeSynergia.form)", with: .init(
            body: #"<div class="container-background"><p>Wiadomość została wysłana.</p></div>"#))
        let repo = repository()
        let writing = MessageWriting(.reply(to: 7), in: repo, blank: blankReply)
        writing.draft.text = "Będę"

        // Act
        let isSent = await writing.send(to: ["12"])
        writing.keep()

        // Assert
        XCTAssertTrue(isSent)
        XCTAssertNil(repo.draft(.reply(to: 7)))
        let request = try XCTUnwrap(FakeLibrus.requests(containing: "\(FakeSynergia.form) ").first)
        for field in ["requestkey=k1", "DoKogo%5B%5D=12", "temat=RE%3A+Zebranie", "tresc=B%C4%99d%C4%99"] {
            XCTAssertTrue(request.contains(field), field)
        }
    }

    func testARefusedMessageStaysAsADraft() async throws {
        FakeLibrus.answer("POST \(FakeSynergia.form)", with: .init(
            body: #"<div class="container-background"><p>Wiadomość nie została wysłana.</p></div>"#))
        let repo = repository()
        let writing = MessageWriting(.reply(to: 7), in: repo, blank: blankReply)
        writing.draft.text = "Będę"

        let isSent = await writing.send(to: ["12"])

        XCTAssertFalse(isSent)
        XCTAssertTrue(try XCTUnwrap(writing.problem).contains("nie została wysłana"))
        XCTAssertEqual(repo.draft(.reply(to: 7))?.text, "Będę")
    }

    func testAMessageThatMayHaveGoneOutIsNotSentTwice() async throws {
        FakeLibrus.answer("POST \(FakeSynergia.form)", with: .lost)
        let writing = MessageWriting(.reply(to: 7), in: repository(), blank: blankReply)
        writing.draft.text = "Będę"

        let isSent = await writing.send(to: ["12"])

        XCTAssertFalse(isSent)
        XCTAssertTrue(try XCTUnwrap(writing.problem).contains("Wysłane"))
        XCTAssertEqual(FakeLibrus.requests(containing: "\(FakeSynergia.form) ").count, 1)
    }

    // MARK: - From a notification

    private let day = LibrusDate.fromYMD("2026-12-28")!

    func testWhereANotificationLeadsSurvivesTheTripThroughIOS() {
        for target: PulpitTarget in [.message(id: 7), .plan(day: day), .list(.grades), .list(.messages)] {
            let route = NotificationRoute(child: "2222222u", target: target)
            XCTAssertTrue(PropertyListSerialization.propertyList(route.userInfo, isValidFor: .binary))
            XCTAssertEqual(NotificationRoute(userInfo: route.userInfo), route)
        }
        XCTAssertNil(NotificationRoute(userInfo: [:]))
        XCTAssertNil(NotificationRoute(userInfo: ["child": "2222222u", "screen": "nieznany"]))
    }

    func testEveryNotificationKnowsWhereItLeads() async {
        // Arrange
        let realDelivery = NotificationManager.deliver
        defer { NotificationManager.deliver = realDelivery }
        var routes: [NotificationRoute?] = []
        NotificationManager.deliver = { routes.append(NotificationRoute(userInfo: $0.content.userInfo)) }
        let entry = TimetableEntry(id: "1", lessonNo: 1, start: "08:00", end: "08:45", subject: "Matematyka", teacher: nil,
                                   classroom: nil, originalClassroom: nil, originalDate: nil, isCancelled: true,
                                   isSubstitution: false, note: nil)

        // Act
        await NotificationManager.notifyNewMessages([message(7)], child: "2222222u")
        await NotificationManager.notifyNewMessages([message(7), message(8)], child: "2222222u")
        await NotificationManager.notifyTimetableChanges([.init(date: day, kind: .cancelled, entry: entry)], child: "2222222u")

        // Assert
        XCTAssertEqual(routes, [PulpitTarget.message(id: 7), .list(.messages), .plan(day: day)]
            .map { NotificationRoute(child: "2222222u", target: $0) })
    }

    func testATappedMessageOpensWithTheRightChildEvenWhenItIsNewerThanTheList() async {
        // Arrange
        FakeLibrus.answer(FakeSynergia.inbox, with: FakeSynergia.list([7]))
        let app = AppState(session: session())
        await app.bootstrap()
        FakeLibrus.answer(FakeSynergia.inbox, with: FakeSynergia.list([8, 7]))
        let epoch = app.navigationEpoch

        // Act
        await app.open(NotificationRoute(child: FakeFamily.stas.login, target: .message(id: 8)), isInBar: true)

        // Assert
        XCTAssertEqual(app.repository?.account, FakeFamily.stas)
        XCTAssertEqual(app.selectedTab, .messages)
        XCTAssertEqual(app.focusedMessageID, 8)
        XCTAssertEqual(app.repository?.hasInInbox(8), true)
        XCTAssertGreaterThan(app.navigationEpoch, epoch, "otwarty formularz albo wiadomość nie może zasłonić ekranu")
    }

    func testATappedMessageThatIsGoneLeavesTheParentOnTheList() async {
        FakeLibrus.answer(FakeSynergia.inbox, with: FakeSynergia.list([7]))
        let app = AppState(session: session())
        await app.bootstrap()
        app.selectedTab = .grades

        await app.open(NotificationRoute(child: FakeFamily.zosia.login, target: .message(id: 99)), isInBar: false)

        XCTAssertNil(app.focusedMessageID)
        XCTAssertEqual(app.selectedTab, .dashboard)
        XCTAssertEqual(app.openedFromPulpit, .messages)
    }

    func testANotificationAboutAnUnlinkedChildChangesNothing() async {
        let app = AppState(session: session())
        await app.bootstrap()
        let epoch = app.navigationEpoch

        await app.open(NotificationRoute(child: "9999999u", target: .list(.grades)), isInBar: true)

        XCTAssertEqual(app.repository?.account, FakeFamily.zosia)
        XCTAssertEqual(app.selectedTab, .dashboard)
        XCTAssertEqual(app.navigationEpoch, epoch)
        XCTAssertNil(app.repository?.lastError)
    }
}
