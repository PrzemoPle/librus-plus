import Foundation

/// Fetching a file attached to a message.
///
/// Synergia only redirects to a one-time address in the Librus file store. The usual
/// one is `sandbox.librus.pl/GetFile/<key>`, with the file at `…/get`; the older one
/// carries a `singleUseKey` that has to be asked about until the file is ready.
extension MessagesClient {
    private static let fileStoreHost = "sandbox.librus.pl"
    private static let fileStoreAction = "https://\(fileStoreHost)/index.php?action="
    private static let keyPattern = #"singleUseKey=([0-9A-Za-z_-]+)"#
    private static let readyChecks = 10
    private static let readyCheckPause: Duration = .seconds(2)
    /// A scan sent over a weak connection takes longer than any page.
    private static let fileTimeout: TimeInterval = 10 * 60

    /// The file in a temporary place, and the name the file store gives it.
    func download(_ attachment: Attachment) async throws -> (file: URL, name: String?) {
        let address = try await fileStoreAddress(of: attachment)
        if address.absoluteString.contains("CSDownloadFailed") {
            throw APIError.fileUnavailable("CSDownloadFailed")
        }
        guard let key = HTTP.firstMatch(Self.keyPattern, in: address.absoluteString) else {
            return try await fetchFile(address.appendingPathComponent("get"))
        }
        try await waitUntilReady(key)
        guard let file = URL(string: "\(Self.fileStoreAction)CSDownload&singleUseKey=\(key)") else {
            throw APIError.fileUnavailable("klucz")
        }
        return try await fetchFile(file)
    }

    /// Where Synergia sends us for the file. The redirect is read, not followed: only
    /// the Librus file store may be asked for a child's documents.
    private func fileStoreAddress(of attachment: Attachment) async throws -> URL {
        let page = Librus.synergiaBase
            .appendingPathComponent("wiadomosci/pobierz_zalacznik/\(attachment.messageId)/\(attachment.fileId)")
        while true {
            let isNewSession = try await ensureSynergiaSession()
            let response = try await redirect(from: page)
            let target = response?.value(forHTTPHeaderField: "Location")
                .flatMap { URL(string: $0, relativeTo: page)?.absoluteURL }
            if let target, Self.isFileStore(target) { return target }
            // Anything else is the login page: the web session ran out.
            invalidateSession()
            guard !isNewSession else {
                throw APIError.fileUnavailable("[\(response?.statusCode ?? 0)] \(target?.host ?? "bez adresu pliku")")
            }
        }
    }

    static func isFileStore(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == fileStoreHost
    }

    private func redirect(from url: URL) async throws -> HTTPURLResponse? {
        var request = URLRequest(url: url)
        request.setValue(Librus.browserUserAgent, forHTTPHeaderField: "User-Agent")
        do {
            return try await http.data(for: request, delegate: RedirectReader()).1 as? HTTPURLResponse
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }

    private final class RedirectReader: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private func waitUntilReady(_ key: String) async throws {
        var status = "?"
        for _ in 0..<Self.readyChecks {
            let (data, _) = try await post("\(Self.fileStoreAction)CSCheckKey", pairs: [("singleUseKey", key)])
            let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            status = answer?["status"] as? String ?? "?"
            if status == "ready" { return }
            guard status == "not_downloaded_yet" else { break }
            try await Task.sleep(for: Self.readyCheckPause)
        }
        throw APIError.fileUnavailable("CSCheckKey: \(status)")
    }

    private func fetchFile(_ url: URL) async throws -> (file: URL, name: String?) {
        let config = HTTP.sessionConfiguration()
        config.timeoutIntervalForResource = Self.fileTimeout
        config.httpCookieStorage = http.configuration.httpCookieStorage
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue(Librus.browserUserAgent, forHTTPHeaderField: "User-Agent")
        let file: URL, response: URLResponse
        do {
            (file, response) = try await session.download(for: request)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        let answer = response as? HTTPURLResponse
        let isNamed = answer?.value(forHTTPHeaderField: "Content-Disposition") != nil
        // A page instead of a file is an error notice, unless Librus calls it a file.
        let isPage = response.mimeType == "text/html" && !isNamed
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard answer?.statusCode == 200, !isPage, size > 0 else {
            try? FileManager.default.removeItem(at: file)
            throw APIError.fileUnavailable("[\(answer?.statusCode ?? 0)] \(response.mimeType ?? "?"), \(size) B")
        }
        return (file, isNamed ? response.suggestedFilename : nil)
    }
}
