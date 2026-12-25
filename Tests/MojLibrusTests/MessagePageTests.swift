import XCTest
@testable import MojLibrus

/// Reading single pages of the message module, and the small rules around them.
final class MessagePageTests: XCTestCase {
    private func page(_ body: String, after: String = "") -> String {
        #"<div class="container-message"><div class="container-message-content">\#(body)</div>\#(after)</div>"#
    }

    // MARK: - Text

    func testKeepsLinesApartHoweverTheyAreWritten() {
        func text(_ body: String) -> String? { MessagesClient.parseContent(page(body), folder: .received)?.text }
        XCTAssertEqual(text("Dzień dobry,<br>\nzebranie o 17:30.<div>Sala&nbsp;12</div><p>Do widzenia</p>"),
                       "Dzień dobry,\nzebranie o 17:30.\nSala 12\n\nDo widzenia")
        XCTAssertEqual(text("<p>Pierwszy</p><p>Drugi</p>"), "Pierwszy\n\nDrugi")
        XCTAssertEqual(text("<div>Raz</div><div>dwa</div><div><br></div><div>trzy</div>"), "Raz\ndwa\n\ntrzy")
        XCTAssertEqual(text("Zabrać:<ul><li>strój</li>\n<li>buty</li></ul>"), "Zabrać:\nstrój\nbuty")
    }

    func testAPageWithoutAMessageIsNotAMessage() {
        XCTAssertNil(MessagesClient.parseContent("<html><body>Zaloguj się</body></html>", folder: .received))
    }

    func testKeepsWhereALinkLeads() {
        func text(_ html: String) -> String { MessagesClient.plainText(html) }
        XCTAssertEqual(text(#"Zapisy <a href="https://example.com/z?a=1&amp;b=2" target="_blank">tutaj</a>."#),
                       "Zapisy tutaj (https://example.com/z?a=1&b=2).")
        XCTAssertEqual(text(#"<a href="https://example.com/z">https://example.com/z</a>"#), "https://example.com/z")
        XCTAssertEqual(text(#"<a href="https://example.com/dlugi/adres">https://example.com/dl...</a>"#),
                       "https://example.com/dlugi/adres")
        XCTAssertEqual(text(#"<a href="mailto:a@example.com">a@example.com</a>"#), "a@example.com")
    }

    // MARK: - Attachments

    func testReadsAttachmentsHoweverTheyAreWritten() {
        let files = """
        <table><tr><td>Pliki:</td></tr>
        <tr><td>regulamin.pdf</td><td><img src="x.png" onclick="otworz_w_nowym_oknie('\\/wiadomosci\\/pobierz_zalacznik\\/111\\/555','o2',420,250)"></td></tr>
        <tr><td><!-- icon --><img src="doc.png"><!-- name --> Zgoda na wycieczkę.docx</td>
          <td><img onclick="window.location.href='/wiadomosci/pobierz_zalacznik/111/556';"></td></tr>
        <tr><td></td><td><a href="/wiadomosci/pobierz_zalacznik/111/557"></a></td></tr></table>
        """
        let found = MessagesClient.parseContent(page("Treść", after: files), folder: .received)?.attachments
        XCTAssertEqual(found?.map(\.name), ["regulamin.pdf", "Zgoda na wycieczkę.docx", "Załącznik 3"])
        XCTAssertEqual(found?.map(\.fileId), [555, 556, 557])
        XCTAssertEqual(found?.map(\.messageId), [111, 111, 111])
    }

    func testAMessageWithoutFilesHasNoAttachments() {
        XCTAssertEqual(MessagesClient.parseContent(page("Treść"), folder: .received)?.attachments, [])
    }

    func testFilesComeOnlyFromTheLibrusStore() throws {
        func isTrusted(_ address: String) throws -> Bool {
            MessagesClient.isFileStore(try XCTUnwrap(URL(string: address)))
        }
        XCTAssertTrue(try isTrusted("https://sandbox.librus.pl/GetFile/abc"))
        XCTAssertFalse(try isTrusted("http://sandbox.librus.pl/GetFile/abc"))
        XCTAssertFalse(try isTrusted("https://sandbox.librus.pl.example.com/GetFile/abc"))
        XCTAssertFalse(try isTrusted("https://synergia.librus.pl/loguj"))
    }

    func testFileNamesAreSafeAndKeepTheirType() {
        func name(_ shown: String, _ sent: String? = nil) -> String {
            AttachmentFiles.fileName(shown: shown, sent: sent)
        }
        XCTAssertEqual(name("Zgoda na wycieczkę.docx"), "Zgoda na wycieczkę.docx")
        XCTAssertEqual(name("../../tajne/plik.pdf"), "_.._tajne_plik.pdf")
        XCTAssertEqual(name("Załącznik 1", "skan_0012.jpg"), "Załącznik 1.jpg")
        XCTAssertEqual(name("Plan na 5.12. czwartek", "plan.pdf"), "Plan na 5.12. czwartek.pdf")
        XCTAssertEqual(name(""), "załącznik")
        XCTAssertLessThanOrEqual(name(String(repeating: "a", count: 400) + ".pdf").count, 104)
    }

    // MARK: - Pages of a folder

    func testReadsHowManyPagesThereAre() {
        XCTAssertEqual(MessagesClient.parsePageCount(#"<div class="pagination"><span>1 z 3</span></div>"#), 3)
        XCTAssertEqual(MessagesClient.parsePageCount(#"<div class="pagination"><b>Strona</b> <span>12&nbsp;z&nbsp;40</span></div>"#), 40)
        XCTAssertNil(MessagesClient.parsePageCount("<p>Spotkanie 1 z 3</p>"))
    }

    private func message(_ id: Int) -> MessageItem {
        MessageItem(id: id, subject: "Temat \(id)", correspondent: "Anna Nowak",
                    sentDate: Date(timeIntervalSince1970: Double(id) * 1_000), readDateServer: nil,
                    hasAttachments: false, body: nil)
    }

    private func messages(_ ids: ClosedRange<Int>) -> [MessageItem] { ids.reversed().map(message) }

    func testOlderPagesAddUpWithoutRepeats() {
        // Arrange
        var older = OlderMessages()
        let newest = messages(101...150)
        older.newestPageChanged(from: [], to: newest, pageCount: 3)
        XCTAssertTrue(older.hasMore)

        // Act — message 101 slid down to the second page in the meantime.
        older.append(messages(52...101), pageCount: 3, newest: newest)

        // Assert
        XCTAssertEqual(older.items.map(\.id), Array((52...100).reversed()))
        XCTAssertTrue(older.hasMore)
        older.append(messages(1...51), pageCount: 3, newest: newest)
        XCTAssertEqual(older.items.count, 100)
        XCTAssertFalse(older.hasMore)
    }

    func testNewsPushesMessagesDownInsteadOfLosingThem() {
        var older = OlderMessages()
        let before = messages(101...150)
        older.newestPageChanged(from: [], to: before, pageCount: 3)
        older.append(messages(51...100), pageCount: 3, newest: before)

        let now = messages(103...152)
        older.newestPageChanged(from: before, to: now, pageCount: 4)

        XCTAssertEqual((now + older.items).map(\.id), Array((51...152).reversed()))
        XCTAssertTrue(older.hasMore)
    }

    func testAWholePageOfNewsStartsTheListOver() {
        var older = OlderMessages()
        let before = messages(101...150)
        older.newestPageChanged(from: [], to: before, pageCount: 3)
        older.append(messages(51...100), pageCount: 3, newest: before)

        older.newestPageChanged(from: before, to: messages(201...250), pageCount: 5)

        XCTAssertEqual(older.items, [])
        XCTAssertEqual(older.nextPage, 1)
        XCTAssertTrue(older.hasMore)
    }

    func testWithoutAPageCountAFullPageMeansThereMayBeMore() {
        var older = OlderMessages()
        older.newestPageChanged(from: [], to: messages(1...50), pageCount: nil)
        XCTAssertTrue(older.hasMore)
        older.newestPageChanged(from: [], to: messages(1...49), pageCount: nil)
        XCTAssertFalse(older.hasMore)
    }

    // MARK: - Was it sent?

    private func outcome(_ html: String, at address: String = "https://synergia.librus.pl/wiadomosci/2/5") -> APIError? {
        do {
            try MessagesClient.checkSent(html, at: URL(string: address))
            return nil
        } catch {
            return error as? APIError
        }
    }

    func testARefusalIsNotTakenForSuccess() {
        let refused = #"<div class="container-background"><p>Wiadomość nie została wysłana.</p></div>"#
        XCTAssertEqual(outcome(refused), .messageRejected("Wiadomość nie została wysłana."))
    }

    func testAConfirmedMessageIsSent() {
        XCTAssertNil(outcome(#"<div class="container-background"><p>Wiadomość została wysłana.</p></div>"#))
        XCTAssertNil(outcome("<html></html>", at: "https://synergia.librus.pl/wiadomosci/6"))
    }

    func testSilenceIsNeitherSuccessNorRefusal() {
        XCTAssertEqual(outcome("<html></html>"), .messageNotConfirmed(nil))
        XCTAssertEqual(outcome(#"<div class="container-background"><p>Proszę czekać</p></div>"#),
                       .messageNotConfirmed("Proszę czekać"))
    }
}
