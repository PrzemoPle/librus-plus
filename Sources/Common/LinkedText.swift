import SwiftUI

/// Text from school in which links, e-mails, phone numbers and addresses can be tapped.
struct LinkedText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(TextLinks.marked(in: text)).textSelection(.enabled)
    }
}

enum TextLinks {
    struct Link: Equatable {
        let range: NSRange
        let url: URL
    }

    private static let schemes: Set<String> = ["http", "https", "mailto"]

    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.address.rawValue)

    /// Nine digits the way Poles write them, "+48" or not. The system detector also
    /// takes parts of bank account and PESEL numbers for phones, hence our own rule:
    /// nothing that continues a longer row of digits.
    private static let phone = try? NSRegularExpression(pattern: #"""
        (?x) (?<! [\d+] ) (?<! \d [\ \u00A0./-] )
        (?: (?: \+ | 00 ) 48 [\ \u00A0-]? )?
        (?: [1-9]\d{2} [\ \u00A0-]? \d{3} [\ \u00A0-]? \d{3}
          | \(? [1-9]\d \)? [\ \u00A0-]? \d{3} [\ \u00A0-]? \d{2} [\ \u00A0-]? \d{2} )
        (?! \d ) (?! [\ \u00A0./-] \d )
        """#)

    static func marked(in text: String) -> AttributedString {
        var out = AttributedString(text)
        for link in find(in: text) {
            guard let range = Range(link.range, in: out) else { continue }
            out[range].link = link.url
            out[range].swiftUI.underlineStyle = .single // not by colour alone
        }
        return out
    }

    static func find(in text: String) -> [Link] {
        let whole = NSRange(text.startIndex..., in: text)
        let source = text as NSString
        let detected = detector?.matches(in: text, range: whole) ?? []

        let web = detected.compactMap { match -> Link? in
            guard match.resultType == .link, let url = match.url,
                  schemes.contains(url.scheme?.lowercased() ?? "") else { return nil }
            return Link(range: match.range, url: url)
        }
        let phones = (phone?.matches(in: text, range: whole) ?? []).compactMap { match -> Link? in
            let number = source.substring(with: match.range).filter { "+0123456789".contains($0) }
            return URL(string: "tel:\(number)").map { Link(range: match.range, url: $0) }
        }
        let places = detected.compactMap { match -> Link? in
            // Without a house number it is as often a surname as a street.
            guard match.resultType == .address,
                  match.addressComponents?[.street]?.contains(where: \.isNumber) == true else { return nil }
            return mapURL(source.substring(with: match.range)).map { Link(range: match.range, url: $0) }
        }

        // In order of certainty: digits inside a web address are not a phone number.
        var found: [Link] = []
        for link in web + phones + places
        where !found.contains(where: { NSIntersectionRange($0.range, link.range).length > 0 }) {
            found.append(link)
        }
        return found
    }

    private static func mapURL(_ address: String) -> URL? {
        var url = URLComponents(string: "https://maps.apple.com/")
        let line = address.split(whereSeparator: \.isNewline).joined(separator: ", ")
        url?.queryItems = [URLQueryItem(name: "q", value: line)]
        return url?.url
    }
}
