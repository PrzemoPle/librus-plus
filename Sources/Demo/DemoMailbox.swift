import Foundation

/// The inboxes of the made-up children, as the Synergia pages the app reads. A message
/// written in the preview lands in "Wysłane" and goes no further.
final class DemoMailbox: @unchecked Sendable {
    private struct Letter {
        let id: Int
        let person: String
        let subject: String
        let text: String
        let sentAt: Date
        var isUnread = false
        var attachment: String?
        /// Sent letters: when it was opened.
        var readAt: Date?
    }

    static let fileStore = URL(string: "https://sandbox.librus.pl/GetFile/podglad")!
    private static let lettersPerPage = 6

    private let lock = NSLock()
    private var received: [String: [Letter]] = [:]
    private var sent: [String: [Letter]] = [:]

    init(openedAt now: Date) {
        let today = LibrusDate.calendar.startOfDay(for: now)
        func ago(_ days: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = LibrusDate.addDays(-days, to: today)
            return LibrusDate.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        let zosia = DemoChild.zosia.login, stas = DemoChild.stas.login
        // The same letter to both children: the Pulpit shows it once.
        let theatre = (subject: "Zgoda na wyjście do teatru", text: """
        Dzień dobry,
        w załączniku przesyłam zgodę na wyjście do teatru. Proszę o jej podpisanie i przekazanie przez dziecko.
        Zbiórka o 8:15 przy wejściu do szkoły.

        Pozdrawiam
        Anna Wiśniewska
        """, attachment: "Zgoda na wyjście.pdf")

        received[zosia] = [
            Letter(id: 101, person: "Wiśniewska Anna", subject: theatre.subject, text: theatre.text,
                   sentAt: ago(1, 14, 32), isUnread: true, attachment: theatre.attachment),
            Letter(id: 102, person: "Zieliński Piotr", subject: "Zajęcia wyrównawcze z matematyki", text: """
            Dzień dobry,
            od przyszłego tygodnia zajęcia wyrównawcze odbywają się w środy na siódmej lekcji, w sali 12.
            """, sentAt: ago(2, 18, 5), isUnread: true),
            Letter(id: 103, person: "Kamińska Ewa", subject: "Projekt z historii", text: """
            Przypominam o projektach. Można je oddać na papierze albo jako prezentację.
            """, sentAt: ago(4, 15, 10)),
            Letter(id: 104, person: "Sekretariat szkoły", subject: "Legitymacje szkolne", text: """
            Nowe legitymacje są do odebrania w sekretariacie, codziennie od 7:30 do 15:00.
            """, sentAt: ago(7, 9, 45)),
            Letter(id: 105, person: "Mazur Olga", subject: "Konkurs języka angielskiego", text: """
            Zapraszam do udziału w szkolnym konkursie. Zgłoszenia przyjmuję do końca miesiąca.
            """, sentAt: ago(10, 13, 20)),
            Letter(id: 106, person: "Lis Marek", subject: "Zawody sportowe", text: """
            Gratuluję wyniku na zawodach międzyszkolnych. Dyplom czeka w pokoju nauczycielskim.
            """, sentAt: ago(15, 16, 0)),
            Letter(id: 107, person: "Wiśniewska Anna", subject: "Składka klasowa", text: """
            Przypominam o składce klasowej. Zbiera ją skarbnik klasy.
            """, sentAt: ago(24, 17, 40)),
            Letter(id: 108, person: "Wiśniewska Anna", subject: "Zebranie: podsumowanie", text: """
            Dziękuję za obecność na zebraniu. Najważniejsze ustalenia rozdam dzieciom na papierze.
            """, sentAt: ago(31, 19, 15)),
        ]
        received[stas] = [
            Letter(id: 201, person: "Wiśniewska Anna", subject: theatre.subject, text: theatre.text,
                   sentAt: ago(1, 14, 32), isUnread: true, attachment: theatre.attachment),
            Letter(id: 202, person: "Wójcik Joanna", subject: "Wycieczka do lasu: co zabrać", text: """
            Proszę o wygodne buty, kurtkę przeciwdeszczową i drugie śniadanie. Wracamy przed 13:00.
            """, sentAt: ago(5, 16, 25)),
            Letter(id: 203, person: "Dąbrowska Katarzyna", subject: "Materiały na plastykę", text: """
            Na najbliższe zajęcia potrzebne będą farby plakatowe i blok techniczny.
            """, sentAt: ago(12, 12, 50)),
        ]
        sent[zosia] = [
            Letter(id: 151, person: "Wiśniewska Anna", subject: "Usprawiedliwienie nieobecności", text: """
            Dzień dobry,
            proszę o usprawiedliwienie nieobecności córki z powodu choroby.
            """, sentAt: ago(9, 7, 50), readAt: ago(9, 9, 12)),
            Letter(id: 152, person: "Kamińska Ewa", subject: "Pytanie o projekt", text: """
            Dzień dobry,
            czy projekt można przygotować w parach?
            """, sentAt: ago(3, 20, 5)),
        ]
        sent[stas] = [
            Letter(id: 251, person: "Wójcik Joanna", subject: "Wycieczka do lasu", text: """
            Dzień dobry,
            potwierdzam udział syna w wycieczce.
            """, sentAt: ago(4, 18, 30), readAt: ago(3, 8, 5)),
        ]
    }

    // MARK: - Pages

    /// `form` is nil when a page is only being opened.
    func answer(at path: String, form: [URLQueryItem]?, from child: DemoChild) -> DemoLibrus.Answer {
        let parts = path.split(separator: "/").map(String.init)
        if parts.first == "loguj" {
            return .page("<html></html>",
                         landsOn: Librus.synergiaBase.appendingPathComponent("uczen/centrum_powiadomien"))
        }
        if parts == ["getRecipients"] { return .page(recipients(form ?? [], of: child)) }
        guard parts.first == "wiadomosci" else { return .notFound }

        switch parts.dropFirst().first {
        case "5": return .page(list(letters(received, of: child), folder: 5, form: form))
        case "6": return .page(list(letters(sent, of: child), folder: 6, form: form))
        case "2":
            if let form { return .page(send(form, from: child)) }
            return .page(Self.composeForm)
        case "1" where parts.count > 3:
            let letters = letters(received, of: child) + letters(sent, of: child)
            return letters.first { "\($0.id)" == parts[3] }.map { .page(Self.page(of: $0)) } ?? .notFound
        case "pobierz_zalacznik":
            return DemoLibrus.Answer(status: 302, headers: ["Location": Self.fileStore.absoluteString])
        default: return .notFound
        }
    }

    private func letters(_ folder: @autoclosure () -> [String: [Letter]], of child: DemoChild) -> [Letter] {
        lock.withLock { folder()[child.login] ?? [] }.sorted { $0.sentAt > $1.sentAt }
    }

    private func list(_ letters: [Letter], folder: Int, form: [URLQueryItem]?) -> String {
        let page = form.flatMap { Self.value("numer_strony105", in: $0) }.flatMap { Int($0) } ?? 0
        let pages = max((letters.count + Self.lettersPerPage - 1) / Self.lettersPerPage, 1)
        let rows = letters.dropFirst(page * Self.lettersPerPage).prefix(Self.lettersPerPage).map { letter in
            """
            <tr><td></td><td>\(letter.attachment == nil ? "" : "<img src=\"zalacznik.png\">")</td>\
            <td\(letter.isUnread ? " style=\"font-weight:bold\"" : "")>\(letter.person)</td>\
            <td><a href="/wiadomosci/1/\(folder)/\(letter.id)/f0">\(Self.escaped(letter.subject))</a></td>\
            <td>\(Self.stamp(letter.sentAt))</td></tr>
            """
        }
        return """
        <table class="decorated stretch"><tbody>\(rows.joined())</tbody></table>\(letters.isEmpty ? "Brak wiadomości" : "")
        <div class="pagination"><span>Strona \(page + 1) z \(pages)</span></div>
        """
    }

    private static func page(of letter: Letter) -> String {
        let file = letter.attachment.map {
            "<tr><td>\($0)</td><td><a href=\"/wiadomosci/pobierz_zalacznik/\(letter.id)/1\">Pobierz</a></td></tr>"
        } ?? ""
        return """
        <a href="/wiadomosci/2/6/1/f0">Odpowiedz</a>
        <table><tr><td>\(letter.person)</td><td>\(letter.readAt.map(stamp) ?? "NIE")</td></tr></table>
        <div class="container-message-content">\(escaped(letter.text).replacingOccurrences(of: "\n", with: "<br>"))</div>
        <table>\(file)</table>
        """
    }

    // MARK: - Writing

    private static let composeForm = """
    <form name="formWiadomosci" action="/wiadomosci/2/5" method="post"><input type="hidden" name="requestkey" value="podglad">
    <input type="radio" name="adresat" value="nauczyciel" onclick="adresaci(0)"><label>Nauczyciele</label>
    <input type="radio" name="adresat" value="wychowawca" onclick="adresaci(0)"><label>Wychowawca</label></form>
    """

    private func recipients(_ form: [URLQueryItem], of child: DemoChild) -> String {
        let onlyTutor = Self.value("typAdresata", in: form) == "wychowawca"
        let teachers = DemoSchool.teachers.filter { !onlyTutor || $0.key == child.tutor }
        return teachers.map { id, name in
            """
            <tr class="line0"><td><input type="checkbox" name="DoKogo[]" value="\(id)"></td>\
            <td><label>\(name.last) \(name.first)</label></td></tr>
            """
        }.joined()
    }

    private func send(_ form: [URLQueryItem], from child: DemoChild) -> String {
        let names = form.filter { $0.name == "DoKogo[]" }
            .compactMap { item in item.value.flatMap { Int($0) }.flatMap { DemoSchool.teachers[$0] } }
            .map { "\($0.last) \($0.first)" }
        lock.withLock {
            let id = 900 + sent.values.joined().count
            sent[child.login, default: []].append(Letter(
                id: id, person: names.joined(separator: ", "), subject: Self.value("temat", in: form) ?? "",
                text: Self.value("tresc", in: form) ?? "", sentAt: Date()))
        }
        return #"<div class="container-background"><p>Wiadomość została wysłana.</p></div>"#
    }

    // MARK: - HTML

    private static func value(_ name: String, in form: [URLQueryItem]) -> String? {
        form.first { $0.name == name }?.value
    }

    private static func stamp(_ date: Date) -> String { date.formattedPL("yyyy-MM-dd HH:mm:ss") }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
