import UIKit

/// Answers every request of the preview from memory.
final class DemoLibrus: URLProtocol {
    struct Answer {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        /// The address the answer comes from after redirects.
        var landsOn: URL?

        static func json(_ object: [String: Any]) -> Answer {
            Answer(headers: ["Content-Type": "application/json"],
                   body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
        }

        static func page(_ html: String, landsOn: URL? = nil) -> Answer {
            Answer(headers: ["Content-Type": "text/html; charset=utf-8"], body: Data(html.utf8), landsOn: landsOn)
        }

        static let notFound = Answer(status: 404)
    }

    private static let childHeader = "X-Podglad-Dziecko"

    /// `child` tells the inboxes apart: in the real Synergia a cookie does.
    static func takeOver(_ config: URLSessionConfiguration, child: String?) {
        config.protocolClasses = [DemoLibrus.self]
        if let child { config.httpAdditionalHeaders = [childHeader: child] }
        // Cookies of a stand-in answer never reach the session, so it starts with one.
        let cookie = HTTPCookie(properties: [
            .name: "DZIENNIKSID", .value: "podglad", .path: "/",
            .domain: Librus.synergiaBase.host ?? "synergia.librus.pl",
        ])
        if let cookie { config.httpCookieStorage?.setCookie(cookie) }
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let school = Demo.school, let url = request.url else {
            // The preview is over; a request still on its way ends here.
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        let answer = Self.answer(to: request, at: url, in: school)
        guard let response = HTTPURLResponse(url: answer.landsOn ?? url, statusCode: answer.status,
                                             httpVersion: nil, headerFields: answer.headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // MARK: - Answers

    private static func answer(to request: URLRequest, at url: URL, in school: DemoSchool) -> Answer {
        switch url.host {
        case Librus.apiBase.host:
            let token = request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "")
            guard let child = school.child(token) else { return .notFound }
            let path = String(url.path.dropFirst(Librus.apiBase.path.count + 1))
            return school.records(at: path, query: url.query, of: child).map(Answer.json) ?? .notFound
        case Librus.synergiaBase.host:
            guard let child = school.child(request.value(forHTTPHeaderField: childHeader)) else { return .notFound }
            return school.mailbox.answer(at: url.path, form: form(of: request), from: child)
        case DemoMailbox.fileStore.host:
            return Answer(headers: ["Content-Type": "application/pdf"], body: consentForm)
        default:
            return .notFound
        }
    }

    /// nil when the request carries no form.
    private static func form(of request: URLRequest) -> [URLQueryItem]? {
        guard request.httpMethod == "POST" else { return nil }
        let text = String(decoding: body(of: request), as: UTF8.self).replacingOccurrences(of: "+", with: "%20")
        return URLComponents(string: "?\(text)")?.queryItems ?? []
    }

    /// `URLSession` hands the body over as a stream.
    private static func body(of request: URLRequest) -> Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }

    /// The attachment of the made-up message: one A4 page.
    private static var consentForm: Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let text = page.insetBy(dx: 64, dy: 72)
            ("Zgoda na wyjście do teatru" as NSString).draw(
                in: text, withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)])
            ("""
            Wyrażam zgodę na udział mojego dziecka w wyjściu do teatru.

            Imię i nazwisko dziecka: ....................................................

            Data i podpis rodzica: .......................................................

            To przykładowy dokument z podglądu aplikacji Dzienniczek.
            """ as NSString).draw(
                in: text.offsetBy(dx: 0, dy: 56), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
        }
    }
}
