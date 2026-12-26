import Foundation

/// The address a widget opens the app with: the plan of one child, on the day shown.
/// `dzienniczek://plan?child=…&day=2026-12-15`
struct WidgetLink: Equatable {
    let child: String
    let day: Date?

    private static let scheme = "dzienniczek"
    private static let host = "plan"

    init(child: String, day: Date?) {
        self.child = child
        self.day = day
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme, url.host == Self.host,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let child = items.first(where: { $0.name == "child" })?.value, !child.isEmpty else { return nil }
        self.child = child
        day = LibrusDate.fromYMD(items.first { $0.name == "day" }?.value)
    }

    var url: URL? {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = Self.host
        parts.queryItems = [URLQueryItem(name: "child", value: child)]
            + (day.map { [URLQueryItem(name: "day", value: LibrusDate.ymdString($0))] } ?? [])
        return parts.url
    }
}

extension WidgetMoment {
    var link: URL? {
        guard let login else { return nil }
        if case .lessons(_, let day) = content { return WidgetLink(child: login, day: day).url }
        return WidgetLink(child: login, day: nil).url
    }
}
