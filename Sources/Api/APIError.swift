import Foundation

/// User-facing (Polish) error type for every Librus interaction.
enum APIError: LocalizedError, Equatable {
    case network(String)
    case emptyResponse
    case decoding(String)
    case invalidCredentials
    case captchaNeeded
    case tokenExpired
    case accessDenied(String?)
    case maintenance
    case notFound
    case server(code: Int, body: String?)
    case librus(code: String, message: String?)
    /// The web inbox didn't open or looks different. The text is for the diagnostics.
    case messageBridgeFailed(String)
    /// Librus refused to send, in its own words.
    case messageRejected(String)
    /// No word on whether the message went out; what Librus said instead, if anything.
    case messageNotConfirmed(String?)
    /// The file store gave no file. The text is for the diagnostics.
    case fileUnavailable(String)

    /// For the diagnostics report: what the parent sees plus what went wrong inside.
    static func technicalDescription(_ error: Error) -> String {
        switch error as? APIError {
        case .messageBridgeFailed(let detail)?, .fileUnavailable(let detail)?:
            return "\(error.localizedDescription) (\(detail))"
        default:
            return error.localizedDescription
        }
    }

    var errorDescription: String? {
        switch self {
        case .network(let d):
            return "Problem z połączeniem: \(d)"
        case .emptyResponse:
            return "Serwer Librusa zwrócił pustą odpowiedź."
        case .decoding(let d):
            return "Nie udało się odczytać danych z Librusa (\(d))."
        case .invalidCredentials:
            return "Portal Librus odrzucił dane logowania. Aplikacja (tak jak oficjalna appka "
                + "Librus) wymaga KONTA LIBRUS — e-mail + hasło założone na konto.librus.pl i "
                + "połączone z Twoją Synergią. Sam login szkolny (np. 1234567u) tu nie zadziała."
        case .captchaNeeded:
            return "Librus poprosił o captchę. Zaloguj się raz przez przeglądarkę na "
                + "portal.librus.pl, a potem spróbuj ponownie w aplikacji."
        case .tokenExpired:
            return "Sesja wygasła — zaloguj się ponownie."
        case .accessDenied(let what):
            if let what, !what.isEmpty { return "Brak dostępu: \(what)." }
            return "Librus odmówił dostępu do tych danych."
        case .maintenance:
            return "Trwa przerwa techniczna w Librusie. Spróbuj później."
        case .notFound:
            return "Nie znaleziono danych."
        case .server(let code, let body):
            return "Błąd serwera Librusa (\(code)). \(body ?? "")"
        case .librus(let code, let message):
            return message ?? "Błąd Librusa: \(code)"
        case .messageBridgeFailed:
            return "Nie udało się otworzyć skrzynki wiadomości. Spróbuj ponownie za chwilę."
        case .messageRejected(let reason):
            return "Librus nie wysłał wiadomości: \(reason)"
        case .messageNotConfirmed(let answer):
            let quote = answer.map { " Odpowiedział: „\($0)”." } ?? ""
            return "Librus nie potwierdził wysłania.\(quote) Zanim wyślesz jeszcze raz, sprawdź "
                + "w folderze Wysłane, czy wiadomość tam jest."
        case .fileUnavailable:
            return "Librus nie wydał tego pliku. Spróbuj ponownie za chwilę albo pobierz go na "
                + "stronie Librusa."
        }
    }

    /// True when the failure says nothing about the data itself: no connection, an
    /// outage, an answer we can't read. False when Librus gave a real answer such as
    /// "this module is off at your school" — a normal state, nothing to warn about.
    static func leavesDataUnknown(_ error: Error) -> Bool {
        guard let api = error as? APIError else { return true }
        switch api {
        case .accessDenied, .notFound, .librus: return false
        case .server(let code, _): return code == 401 || code == 429 || code >= 500
        default: return true
        }
    }

    /// True when signing in again with the stored password can help: the portal
    /// refused the tokens. After a network error or an outage it can't — it would
    /// only send the password over and over and ask for a captcha.
    static func warrantsFullLogin(_ error: Error) -> Bool {
        guard let api = error as? APIError else { return false }
        switch api {
        case .tokenExpired, .librus: return true
        case .server(let code, _): return code == 400 || code == 401
        default: return false
        }
    }

    /// Throws for a server that is down or asks to slow down — an answer that must
    /// not be read as "your token is no longer valid".
    static func throwIfOutage(status: Int) throws {
        if status == 503 { throw APIError.maintenance }
        if status == 429 || status >= 500 { throw APIError.server(code: status, body: nil) }
    }

    /// Maps the `error` string in a failed `OAuth/Token` response.
    static func fromTokenError(_ error: String) -> APIError {
        switch error {
        case "librus_captcha_needed": return .captchaNeeded
        case "invalid_grant": return .invalidCredentials
        case "invalid_client": return .librus(code: error, message: "Nieprawidłowy klient OAuth.")
        case "connection_problems": return .network("connection_problems")
        default: return .librus(code: error, message: nil)
        }
    }

    /// Maps the `Code` field in a failed `2.0/*` response.
    static func fromAPICode(_ code: String, message: String?) -> APIError {
        switch code {
        case "TokenIsExpired": return .tokenExpired
        case "Request is denied", "AccessDeny": return .accessDenied(message)
        case "Resource not found", "NotFound": return .notFound
        case "LuckyNumberIsNotActive": return .accessDenied("szczęśliwy numerek nie jest aktywny")
        case "Maintenance": return .maintenance
        default: return .librus(code: code, message: message)
        }
    }
}
