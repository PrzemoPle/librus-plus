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
        /// No connection at all.
        var isOffline = false

        static func json(_ body: String, delay: TimeInterval = 0) -> Answer { Answer(body: body, delay: delay) }
        static let broken = Answer(status: 500, body: "awaria")
        static let maintenance = Answer(status: 503, body: "<html>przerwa techniczna</html>")
        static let offline = Answer(isOffline: true)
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
    }

    /// `path` without the API prefix: "Grades", "/oauth2/access_token". To answer one
    /// child or one week only, say so: "tb Grades", "Timetables?weekStart=2026-12-21".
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
        if answer.isOffline {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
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
        return lock.withLock {
            requests.append("\(token) \(path)\(query)")
            // The most specific answer wins.
            let keys = ["\(token) \(path)\(query)", "\(token) \(path)", "\(path)\(query)", path]
            return keys.lazy.compactMap { overrides[$0] }.first ?? defaults[path].map { .json($0) } ?? .broken
        }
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
