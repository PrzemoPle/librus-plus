import Foundation
@testable import MojLibrus

/// Librus and its portal, answering from memory. Every endpoint has a valid, empty
/// answer; a test overrides only what it is about.
final class FakeLibrus: URLProtocol {
    struct Answer {
        var status = 200
        var body = "{}"
        var headers: [String: String] = [:]
        /// Seconds before the answer goes out.
        var delay: TimeInterval = 0
        /// Fails instead of answering.
        var failure: URLError.Code?
        /// The address the answer comes from after redirects.
        var landsOn: URL?

        static func json(_ body: String, delay: TimeInterval = 0) -> Answer { Answer(body: body, delay: delay) }
        static let broken = Answer(status: 500, body: "awaria")
        static let maintenance = Answer(status: 503, body: "<html>przerwa techniczna</html>")
        /// No connection at all.
        static let offline = Answer(failure: .notConnectedToInternet)
        /// The connection broke after the request had gone out.
        static let lost = Answer(failure: .networkConnectionLost)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var overrides: [String: Answer] = [:]
    nonisolated(unsafe) private static var requests: [String] = []

    // MARK: - For the tests

    static func install() {
        lock.withLock { overrides = [:]; requests = [] }
        HTTP.testProtocols = [FakeLibrus.self]
    }

    static func uninstall() {
        HTTP.testProtocols = []
        HTTP.testCookies = []
    }

    /// `path` without the API prefix: "Grades", "/oauth2/access_token". To answer one
    /// child or one week only, say so: "tb Grades", "Timetables?weekStart=2026-12-21".
    /// To answer a form: "POST /wiadomosci/2/5", or the path with the whole body.
    static func answer(_ path: String, with answer: Answer) {
        lock.withLock { overrides[path] = answer }
    }

    static func forgetRequests() {
        lock.withLock { requests = [] }
    }

    /// "ta Timetables?weekStart=2026-12-21" — the bearer token tells the children apart.
    static func requests(containing text: String) -> [String] {
        lock.withLock { requests.filter { $0.contains(text) } }
    }

    // MARK: - Sample data

    static let me = #"{"Me":{"Account":{"FirstName":"Zosia","LastName":"Nowak"},"User":{"FirstName":"Zosia","LastName":"Nowak"}}}"#
    static let subjects = #"{"Subjects":[{"Id":3,"Name":"Matematyka","Short":"mat"}]}"#
    static let categories = #"{"Categories":[{"Id":7,"Name":"Sprawdzian","Weight":5,"CountToTheAverage":true}]}"#

    static func grades(_ grades: [(id: Int, mark: String)]) -> String {
        let list = grades.map {
            #"{"Id":\#($0.id),"Grade":"\#($0.mark)","AddDate":"2026-12-01 10:00:00","Semester":1,"Category":{"Id":7},"Subject":{"Id":3}}"#
        }
        return #"{"Grades":[\#(list.joined(separator: ","))]}"#
    }

    static func timetable(on date: Date, lessons: [String]) -> String {
        #"{"Timetable":{"\#(LibrusDate.ymdString(date))":[[\#(lessons.joined(separator: ","))]]}}"#
    }

    static func lesson(_ no: Int, _ subject: String, cancelled: Bool = false) -> String {
        #"{"LessonNo":\#(no),"HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":3,"Name":"\#(subject)"},"IsSubstitutionClass":false,"IsCanceled":\#(cancelled)}"#
    }

    private static let defaults: [String: String] = [
        "Me": me,
        "Subjects": subjects,
        "Users": #"{"Users":[]}"#,
        "Classrooms": #"{"Classrooms":[]}"#,
        "Grades": #"{"Grades":[]}"#,
        "Grades/Categories": categories,
        "Grades/Comments": #"{"Comments":[]}"#,
        "Lessons": #"{"Lessons":[]}"#,
        "Attendances": #"{"Attendances":[]}"#,
        "Attendances/Types": #"{"Types":[]}"#,
        "SchoolNotices": #"{"SchoolNotices":[]}"#,
        "Schools": #"{"School":{"Name":"Szkoła Podstawowa nr 0"}}"#,
        "HomeWorks": #"{"HomeWorks":[]}"#,
        "HomeWorks/Categories": #"{"Categories":[]}"#,
        "Classes": #"{"Class":{"Id":1,"Number":"6","Symbol":"a"}}"#,
        "Notes": #"{"Notes":[]}"#,
        "Notes/Categories": #"{"Categories":[]}"#,
        "Timetables": #"{"Timetable":{}}"#,
    ]

    // MARK: - URLProtocol

    private var isStopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let answer = Self.recordAndAnswer(request)
        guard answer.delay > 0 else { return send(answer) }
        DispatchQueue.global().asyncAfter(deadline: .now() + answer.delay) { [self] in
            if !Self.lock.withLock({ isStopped }) { send(answer) }
        }
    }

    override func stopLoading() {
        Self.lock.withLock { isStopped = true }
    }

    private func send(_ answer: Answer) {
        if let failure = answer.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        let response = HTTPURLResponse(url: answer.landsOn ?? request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func recordAndAnswer(_ request: URLRequest) -> Answer {
        let url = request.url!
        let path = url.host == Librus.apiBase.host
            ? String(url.path.dropFirst(Librus.apiBase.path.count + 1))
            : url.path
        let token = request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "") ?? "-"
        let query = url.query.map { "?\($0)" } ?? ""
        let form = request.httpMethod == "POST" ? body(of: request) : ""
        return lock.withLock {
            requests.append("\(token) \(path)\(query)\(form.isEmpty ? "" : " \(form)")")
            // The most specific answer wins.
            var keys = ["\(token) \(path)\(query)", "\(token) \(path)", "\(path)\(query)", path]
            if !form.isEmpty { keys.insert(contentsOf: ["\(path) \(form)", "POST \(path)"], at: 0) }
            return keys.lazy.compactMap { overrides[$0] }.first ?? defaults[path].map { .json($0) } ?? .broken
        }
    }

    /// `URLSession` hands the body over as a stream.
    private static func body(of request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else {
            return String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// The message module of Synergia, as far as the app reads it.
enum FakeSynergia {
    static let inbox = "/wiadomosci/5"
    static let sent = "/wiadomosci/6"
    static let form = "/wiadomosci/2/5"

    static func message(_ id: Int) -> String { "/wiadomosci/1/5/\(id)/f0" }

    /// Lets the app in, to empty folders.
    static func open() {
        FakeLibrus.answer("AutoLoginToken", with: .json(#"{"Token":"T"}"#))
        FakeLibrus.answer("/loguj/token/T/przenies/uczen/widok/centrum_powiadomien", with: .init(
            body: "<html></html>", landsOn: Librus.synergiaBase.appendingPathComponent("uczen/centrum_powiadomien")))
        // Cookies of a stand-in answer never reach the session, so it starts with one.
        HTTP.testCookies = [HTTPCookie(properties: [
            .name: "DZIENNIKSID", .value: "s", .domain: "synergia.librus.pl", .path: "/",
        ])].compactMap { $0 }
        FakeLibrus.answer(inbox, with: list([]))
        FakeLibrus.answer(sent, with: list([]))
        FakeLibrus.answer(form, with: .init(body: """
        <form name="formWiadomosci" action="/wiadomosci/2/5" method="post"><input type="hidden" name="requestkey" value="k1"></form>
        """))
    }

    static func list(_ ids: [Int], page: String = "") -> FakeLibrus.Answer {
        let rows = ids.map { id in
            let sentAt = LibrusDate.ymdString(Date(timeIntervalSince1970: 1_700_000_000 + Double(id) * 86_400))
            return """
            <tr><td><input type="checkbox"></td><td></td><td style="font-weight:bold"><a href="/wiadomosci/1/5/\(id)/f0">Anna Nowak</a></td>
            <td><a href="/wiadomosci/1/5/\(id)/f0">Temat \(id)</a></td><td>\(sentAt) 12:00:00</td></tr>
            """
        }
        return .init(body: """
        <table class="decorated stretch"><tbody>\(rows.joined())</tbody></table>
        \(ids.isEmpty ? "Brak wiadomości" : "")<div class="pagination"><span>\(page)</span></div>
        """)
    }

    static func page(_ text: String) -> FakeLibrus.Answer {
        .init(body: """
        <a href="/wiadomosci/2/6/12/7/f0">Odpowiedz</a><div class="container-message-content">\(text)</div>
        """)
    }
}

/// Two children on one Konto LIBRUS, tokens good for hours unless a test says otherwise.
enum FakeFamily {
    static let zosia = AccountSummary(login: "1111111u", studentName: "Zosia Nowak")
    static let stas = AccountSummary(login: "2222222u", studentName: "Staś Nowak")

    static func credentials(
        portalExpired: Bool = false, childTokensExpired: Bool = false, stasTokenExpired: Bool = false
    ) -> Credentials {
        let later = Date().timeIntervalSince1970 + 9_000
        return Credentials(
            login: "rodzic@example.com", password: "haslo-testowe",
            portal: PortalTokens(accessToken: "p", refreshToken: "r", expiry: portalExpired ? 0 : later),
            accounts: [
                .init(login: zosia.login, token: "ta", expiry: childTokensExpired ? 0 : later, studentName: zosia.studentName),
                .init(login: stas.login, token: "tb", expiry: childTokensExpired || stasTokenExpired ? 0 : later,
                      studentName: stas.studentName),
            ],
            selectedLogin: zosia.login
        )
    }
}
