import XCTest
@testable import MojLibrus

/// What can be tapped in a message. A wrong phone number is worse than none.
final class LinkedTextTests: XCTestCase {
    private func links(_ text: String) -> [String] {
        TextLinks.find(in: text).sorted { $0.range.location < $1.range.location }.map(\.url.absoluteString)
    }

    func testWebAndMailAddresses() {
        XCTAssertEqual(links("Zapisy: https://example.com/zapisy?id=5, pytania: sekretariat@example.com"),
                       ["https://example.com/zapisy?id=5", "mailto:sekretariat@example.com"])
        // http or https, depending on the system
        XCTAssertEqual(links("Strona www.example.com").map { URL(string: $0)?.host }, ["www.example.com"])
    }

    func testPhoneNumbersTheWayPolesWriteThem() {
        XCTAssertEqual(links("tel. 600 100 200"), ["tel:600100200"])
        XCTAssertEqual(links("tel. 600-100-200."), ["tel:600100200"])
        XCTAssertEqual(links("tel.600100200"), ["tel:600100200"])
        XCTAssertEqual(links("+48 600 100 200 lub (61) 800 10 20"), ["tel:+48600100200", "tel:618001020"])
        XCTAssertEqual(links("61 800 10 20, wew. 5"), ["tel:618001020"])
    }

    func testOtherNumbersAreNotPhones() {
        for text in [
            "Konto: 12 3456 7890 1234 5678 9012 3456", "Konto: 12345678901234567890123456",
            "PESEL 12345678901", "PESEL 123 456 789 01", "Termin 24.12.2026, godz. 17:30", "Od 2026-12-24 do 2027-01-06",
            "Kwota 1 234 567,89 zł", "Klasy 1, 2, 3", "ISBN 978-83-0000-000-0",
        ] {
            XCTAssertEqual(links(text), [], text)
        }
    }

    func testOnlyAnAddressWithAHouseNumberOpensTheMap() throws {
        let map = try XCTUnwrap(links("Zbiórka: ul. Przykładowa 5, 60-001 Poznań").first.flatMap(URLComponents.init(string:)))
        XCTAssertEqual(map.host, "maps.apple.com")
        XCTAssertEqual(map.queryItems?.first?.value, "ul. Przykładowa 5, 60-001 Poznań")

        // The system takes both for addresses.
        for text in ["Pani Kwiatowa, 60-001 Poznań", "Szkoła, 60-001 Poznań"] {
            XCTAssertEqual(links(text), [], text)
        }
    }

    func testDigitsInsideAWebAddressStayPartOfIt() {
        XCTAssertEqual(links("https://example.com/600100200"), ["https://example.com/600100200"])
    }

    func testOnlyWebAndMailLinksOpen() {
        XCTAssertEqual(links("ftp://example.com/plik javascript:alert(1) file:///etc/hosts"), [])
    }

    func testMarkedTextReadsTheSame() {
        let text = "Zażółć 👩‍👧 gęślą: 600 100 200\nhttps://example.com"
        let marked = TextLinks.marked(in: text)
        XCTAssertEqual(String(marked.characters), text)
        XCTAssertEqual(marked.runs.compactMap { run in run.link.map { _ in String(marked[run.range].characters) } },
                       ["600 100 200", "https://example.com"])
    }
}
