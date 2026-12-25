import Foundation

/// Reading the page of a single message: its text, attachments and read receipts.
extension MessagesClient {
    struct MessageContent: Codable, Equatable, Sendable {
        var text: String
        var senderLoginId: String?
        /// Sent messages: who received it and when they read it.
        var receipts: [Receipt] = []
        var attachments: [Attachment] = []

        struct Receipt: Identifiable, Codable, Hashable, Sendable {
            var id: String { name }
            let name: String
            /// nil = still unread.
            let readAt: String?
        }
    }

    struct Attachment: Identifiable, Codable, Hashable, Sendable {
        let messageId: Int
        let fileId: Int
        let name: String

        var id: String { "\(messageId)-\(fileId)" }
    }

    /// nil when the page holds no message, so that a login page or an outage notice is
    /// never shown (or kept) as what the teacher wrote.
    static func parseContent(_ html: String, folder: Folder) -> MessageContent? {
        // szkolny reads `.container-message-content` — grab it with nesting honoured.
        guard let body = balancedDiv(after: "container-message-content", in: html)
            ?? HTTP.firstMatch(#"<td[^>]*class=["'][^"']*message[^"']*["'][^>]*>(.*?)</td>"#, in: html)
        else { return nil }
        return MessageContent(
            text: plainText(body),
            senderLoginId: HTTP.firstMatch(#"/wiadomosci/2/6/(\d+)"#, in: html),
            receipts: folder == .sent ? parseReceipts(html) : [],
            attachments: parseAttachments(html))
    }

    /// The "Pliki:" table: the name in the first cell of a row, the download address in
    /// a script on the button, usually with escaped slashes (`\/wiadomosci\/…`).
    static func parseAttachments(_ html: String) -> [Attachment] {
        let page = html.replacingOccurrences(of: #"\/"#, with: "/")
        guard let address = try? NSRegularExpression(pattern: #"/wiadomosci/pobierz_zalacznik/(\d+)/(\d+)"#) else {
            return []
        }
        var found: [Attachment] = []
        for match in address.matches(in: page, range: NSRange(page.startIndex..., in: page)) {
            guard let whole = Range(match.range, in: page),
                  let message = Range(match.range(at: 1), in: page).flatMap({ Int(page[$0]) }),
                  let file = Range(match.range(at: 2), in: page).flatMap({ Int(page[$0]) }),
                  !found.contains(where: { $0.fileId == file }) else { continue }
            let name = rowCells(around: whole, in: page).first { !$0.isEmpty }
            found.append(Attachment(messageId: message, fileId: file,
                                    name: name ?? "Załącznik \(found.count + 1)"))
        }
        return found
    }

    /// Texts of the table row that contains `place`.
    private static func rowCells(around place: Range<String.Index>, in html: String) -> [String] {
        guard let start = html[..<place.lowerBound].range(of: "<tr", options: [.backwards, .caseInsensitive]),
              let end = html[place.upperBound...].range(of: "</tr", options: .caseInsensitive) else { return [] }
        return HTTP.allMatches(#"<td[^>]*>(.*?)</td>"#, in: String(html[start.lowerBound..<end.lowerBound]))
            .map { stripHTML($0[1]) }
    }

    /// "Strona 1 z 3" under the list; nil when the page doesn't say.
    static func parsePageCount(_ html: String) -> Int? {
        HTTP.allMatches(#"class=["'][^"']*pagination[^"']*["'][^>]*>(.{0,1500})"#, in: html).lazy
            .compactMap { HTTP.firstMatch(#"\d+\s+z\s+(\d+)"#, in: stripHTML($0[1])) }
            .compactMap { Int($0) }
            .first
    }

    /// Sent-message read table: rows of `odbiorca | data odczytania` where "NIE"
    /// means not read yet.
    private static func parseReceipts(_ html: String) -> [MessageContent.Receipt] {
        var out: [MessageContent.Receipt] = []
        for m in HTTP.allMatches(#"<tr[^>]*>(.*?)</tr>"#, in: html) where m.count > 1 {
            let cells = HTTP.allMatches(#"<td[^>]*>(.*?)</td>"#, in: m[1])
                .compactMap { $0.count > 1 ? stripHTML($0[1]) : nil }
            guard cells.count >= 2 else { continue }
            let name = cells[0]
            let status = cells[1]
            guard name.contains(" "), name.count > 4 else { continue }
            let isDate = status.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil
            let notRead = status.uppercased() == "NIE"
            guard isDate || notRead else { continue }
            out.append(.init(name: name, readAt: isDate ? status : nil))
        }
        return out
    }

    // MARK: - Text

    static func plainText(_ html: String) -> String {
        decodeEntities(
            keepingLinkTargets(in: html)
                .replacingOccurrences(of: "<![CDATA[", with: "")
                .replacingOccurrences(of: "]]>", with: "")
                // Blocks stand on lines of their own, however many of them meet.
                .replacingOccurrences(of: #"(?i)(?:\s*</?(?:div|ul|ol|li|table|tbody|tr|h[1-6])\b[^>]*>\s*)+"#,
                                      with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)<p\b[^>]*>"#, with: "\n", options: .regularExpression)
                // The line break in the source right after a <br> is the same one.
                .replacingOccurrences(of: #"(?i)<br\s*/?>[ \t]*\r?\n?"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)</p>"#, with: "\n\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?s)<[^>]+>"#, with: "", options: .regularExpression)
        )
        .replacingOccurrences(of: #"[ \t\r]+\n"#, with: "\n", options: .regularExpression)
        .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `<a href="https://…">tutaj</a>` → `tutaj (https://…)`. Without the address the
    /// link would be gone together with the tags. A link spelled out stays as it is.
    private static func keepingLinkTargets(in html: String) -> String {
        guard let link = try? NSRegularExpression(
            pattern: #"<a\b[^>]*?href=["']((?:https?://|mailto:|tel:)[^"']+)["'][^>]*>(.*?)</a>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return html }
        let source = html as NSString
        let out = NSMutableString(string: html)
        for match in link.matches(in: html, range: NSRange(location: 0, length: source.length)).reversed() {
            let target = source.substring(with: match.range(at: 1))
                .replacingOccurrences(of: #"(?i)^(mailto|tel):"#, with: "", options: .regularExpression)
            let inner = source.substring(with: match.range(at: 2))
            let label = stripHTML(inner)
            let isCut = label.hasSuffix("…") || label.hasSuffix("...")
            let isAddress = label.contains("://") || label.lowercased().hasPrefix("www.")
                || label.localizedCaseInsensitiveContains(target)
            let text = label.isEmpty || (isAddress && isCut) ? target : isAddress ? inner : "\(inner) (\(target))"
            out.replaceCharacters(in: match.range, with: text)
        }
        return out as String
    }
}
