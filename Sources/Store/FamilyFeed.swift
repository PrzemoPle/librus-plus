import Foundation

/// A message or an announcement nobody has opened yet. The school often sends the
/// same one to every child; that is one row with both names, not two.
struct UnreadItem: Identifiable, Hashable {
    enum Content: Hashable {
        case message(MessageItem)
        case announcement(AnnouncementItem)
    }

    /// The item as it sits in one child's account.
    struct Copy: Hashable {
        let account: AccountSummary
        let content: Content
    }

    let id: String
    let title: String
    let sender: String?
    let date: Date?
    private(set) var copies: [Copy]

    var accounts: [AccountSummary] { copies.map(\.account) }

    var isMessage: Bool {
        if case .message = copies.first?.content { return true }
        return false
    }

    /// What one child hasn't read yet.
    struct Source {
        let account: AccountSummary
        let messages: [MessageItem]
        let announcements: [AnnouncementItem]
    }

    /// Newest first. An undated item goes on top: that is a row Librus laid out in a
    /// way we can't read yet, not an old one.
    static func merged(_ sources: [Source]) -> [UnreadItem] {
        var items: [UnreadItem] = []
        for source in sources {
            // Two alike in one inbox are two letters; only another child's copy is
            // folded in, and each of them once.
            var open: [Key: [Int]] = [:]
            for (index, item) in items.enumerated() {
                if let content = item.copies.first?.content, let key = Key(content) {
                    open[key, default: []].append(index)
                }
            }
            let contents = source.messages.map(Content.message) + source.announcements.map(Content.announcement)
            for content in contents {
                let copy = Copy(account: source.account, content: content)
                if let key = Key(content), let index = open[key]?.first {
                    open[key]?.removeFirst()
                    items[index].copies.append(copy)
                } else {
                    items.append(UnreadItem(copy))
                }
            }
        }
        return items.enumerated()
            .sorted { a, b in
                let (first, second) = (a.element.date ?? .distantFuture, b.element.date ?? .distantFuture)
                return first == second ? a.offset < b.offset : first > second
            }
            .map(\.element)
    }

    /// "dziś", "wczoraj", "17 gru".
    static func when(_ date: Date, now: Date) -> String {
        switch LibrusDate.days(from: now, to: date) {
        case 0: return "dziś"
        case -1: return "wczoraj"
        default: return date.dayMonthShort
        }
    }

    private init(_ copy: Copy) {
        copies = [copy]
        switch copy.content {
        case .message(let m):
            id = "\(copy.account.login)-message-\(m.id)"
            (title, sender, date) = (m.subject, m.correspondent, m.sentDate)
        case .announcement(let a):
            id = "\(copy.account.login)-announcement-\(a.id)"
            (title, sender, date) = (a.subject, a.author, a.date)
        }
    }

    /// What makes two items the same letter. A message counts only with its exact
    /// time: "Zebranie" from the same teacher may well come twice.
    private enum Key: Hashable {
        case message(sender: String, subject: String, date: Date)
        case announcement(author: String?, subject: String, content: String, date: Date?)

        init?(_ content: Content) {
            switch content {
            case .message(let m):
                guard let date = m.sentDate else { return nil }
                self = .message(sender: m.correspondent, subject: m.subject, date: date)
            case .announcement(let a):
                self = .announcement(author: a.author, subject: a.subject, content: a.content, date: a.date)
            }
        }
    }
}

/// A Terminarz entry still to come, with every child it concerns.
struct UpcomingEvent: Identifiable, Equatable {
    let event: CalendarEvent
    private(set) var accounts: [AccountSummary]

    var id: String { "\(accounts.first?.login ?? "")-\(event.id)" }

    /// Nearest first. Entries for `shownDay` are left out: they are on the children's
    /// cards already.
    static func list(
        _ sources: [(account: AccountSummary, events: [CalendarEvent])], shownDay: Date, now: Date
    ) -> [UpcomingEvent] {
        var found: [UpcomingEvent] = []
        for (account, events) in sources {
            for event in events where isAhead(event, now: now) && !isOn(shownDay, event) {
                if let same = found.firstIndex(where: { $0.isSame(as: event) && !$0.accounts.contains(account) }) {
                    found[same].accounts.append(account)
                } else {
                    found.append(UpcomingEvent(event: event, accounts: [account]))
                }
            }
        }
        return found.enumerated()
            .sorted { a, b in
                let (first, second) = (order(a.element.event), order(b.element.event))
                return first == second ? a.offset < b.offset : first < second
            }
            .map(\.element)
    }

    /// "jutro", "czw., 17 gru".
    static func when(_ date: Date, now: Date) -> String {
        switch LibrusDate.days(from: now, to: date) {
        case 0: return "dziś"
        case 1: return "jutro"
        default: return date.formattedPL("EEE, d MMM")
        }
    }

    private static func isOn(_ day: Date, _ event: CalendarEvent) -> Bool {
        event.date.map { LibrusDate.isSameDay($0, day) } ?? false
    }

    /// Once the Pulpit has moved on to tomorrow, of today's entries only an evening
    /// meeting still matters, not the test written this morning.
    private static func isAhead(_ event: CalendarEvent, now: Date) -> Bool {
        guard let date = event.date else { return false }
        let days = LibrusDate.days(from: now, to: date)
        if days != 0 { return days > 0 }
        if let time = event.time.flatMap(LibrusDate.minutesOfDay) { return time > LibrusDate.minutes(of: now) }
        return event.lessonNo == nil
    }

    private static func order(_ event: CalendarEvent) -> Date {
        let minutes = event.time.flatMap(LibrusDate.minutesOfDay) ?? (event.lessonNo ?? 0)
        return (event.date ?? .distantFuture).addingTimeInterval(TimeInterval(minutes * 60))
    }

    private func isSame(as other: CalendarEvent) -> Bool {
        event.date == other.date && event.content == other.content && event.category == other.category
            && event.subject == other.subject && event.lessonNo == other.lessonNo && event.time == other.time
    }
}

/// Which children something is about.
enum FamilyNames {
    /// "Zosia", "Zosia i Staś"; nil when there is only one child and the name would
    /// repeat on every row.
    static func label(_ accounts: [AccountSummary], of total: Int) -> String? {
        guard total > 1 else { return nil }
        let names = accounts.map(\.shortName)
        guard let last = names.last else { return nil }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " i " + last
    }

    /// One text for what went wrong with several children: said once when it is the
    /// same for everyone, otherwise with the names it concerns.
    static func merged(_ problems: [(account: AccountSummary, text: String)], of total: Int) -> String? {
        var texts: [String] = []
        for problem in problems where !texts.contains(problem.text) { texts.append(problem.text) }
        guard !texts.isEmpty else { return nil }
        return texts.map { text in
            let accounts = problems.filter { $0.text == text }.map(\.account)
            guard accounts.count < total, let names = label(accounts, of: total) else { return text }
            return "\(names): \(text)"
        }.joined(separator: "\n")
    }
}
