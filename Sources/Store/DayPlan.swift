import Foundation

/// What the app can honestly say about one child's lessons on one day. "Nie ma
/// lekcji" is a claim, so it takes a plan that was actually fetched.
enum DayPlan: Equatable {
    /// That week is not on the phone yet; a request is running or about to.
    case checking
    /// That week is not on the phone and fetching it failed.
    case unavailable(String)
    /// The plan is known. It may well be empty; cancelled lessons are included.
    case known([TimetableEntry])
}

/// One day's lessons as seen at a given minute.
struct DayLessons: Equatable {
    /// Everything in the plan, cancelled lessons included.
    let all: [TimetableEntry]
    /// Minutes since midnight while the day is today; nil for a day still ahead.
    var nowMinutes: Int?

    /// Lessons that belong together share an hour: more than one only when the
    /// class is split into groups.
    enum Headline: Equatable {
        /// Nothing has started yet.
        case starts([TimetableEntry])
        case ongoing([TimetableEntry])
        case next([TimetableEntry])
        case finished
        case allCancelled
        case free
    }

    init(all: [TimetableEntry], nowMinutes: Int? = nil) {
        self.all = all
        self.nowMinutes = nowMinutes
    }

    init(all: [TimetableEntry], on day: Date, now: Date) {
        self.init(all: all, nowMinutes: LibrusDate.isSameDay(day, now) ? LibrusDate.minutes(of: now) : nil)
    }

    /// Lessons that take place — a cancelled one is never "now" or "next".
    private var held: [TimetableEntry] { all.filter { !$0.isCancelled } }

    var headline: Headline {
        guard let first = held.first else { return all.isEmpty ? .free : .allCancelled }
        guard let nowMinutes else { return .starts(held.filter { $0.start == first.start }) }

        let ongoing = held.filter { $0.isOngoing(nowMinutes: nowMinutes) }
        if !ongoing.isEmpty { return .ongoing(ongoing) }
        let ahead = held.filter { $0.isUpcoming(nowMinutes: nowMinutes) }
        guard let next = ahead.first else { return .finished }
        let group = ahead.filter { $0.start == next.start }
        return ahead.count == held.count ? .starts(group) : .next(group)
    }

    /// Nothing left to wait for. A day cancelled as a whole counts as over only when
    /// it would have ended: until then "wszystkie lekcje odwołane" is the news.
    var isOver: Bool {
        switch headline {
        case .finished, .free: return true
        case .allCancelled:
            guard let nowMinutes, let end = all.compactMap(\.endMinutes).max() else { return false }
            return nowMinutes >= end
        case .starts, .ongoing, .next: return false
        }
    }

    /// "8:55–14:30" — from the first lesson that takes place to the last one.
    var hours: String? {
        guard let from = held.compactMap(\.startMinutes).min(),
              let to = held.compactMap(\.endMinutes).max() else { return nil }
        return "\(LibrusDate.clock(from))–\(LibrusDate.clock(to))"
    }

    /// One line saying what the child is up to.
    var summary: String {
        switch headline {
        case .starts(let lessons):
            // Two groups at 8:00 are one lesson for each child.
            let count = Set(held.map(\.start)).count
            return count == 1 ? "1 lekcja: \(Self.names(lessons))"
                              : "\(Self.lessonCount(count)), pierwsza: \(Self.names(lessons))"
        case .ongoing(let lessons):
            // A hard space: "do" must not be left alone at the end of a line.
            let end = lessons.compactMap(\.endMinutes).max().map { ", do\u{00A0}\(LibrusDate.clock($0))" } ?? ""
            return "Teraz: \(Self.names(lessons))\(end)"
        case .next(let lessons):
            let start = lessons.first?.startMinutes.map { " o\u{00A0}\(LibrusDate.clock($0))" } ?? ""
            return "Następna\(start): \(Self.names(lessons))"
        case .finished: return "Lekcje skończone"
        case .allCancelled: return "Wszystkie lekcje odwołane"
        case .free: return "Nie ma lekcji"
        }
    }

    private static func names(_ lessons: [TimetableEntry]) -> String {
        lessons.map { [$0.subject, $0.classroom.map(RoomLabel.text)].compactMap { $0 }.joined(separator: ", ") }
            .joined(separator: " lub ")
    }

    static func lessonCount(_ n: Int) -> String {
        if n == 1 { return "1 lekcja" }
        let isFew = (2...4).contains(n % 10) && !(12...14).contains(n % 100)
        return "\(n) \(isFew ? "lekcje" : "lekcji")"
    }
}

/// Which day the Pulpit is about: today until the last child is done, then the next
/// day anyone has lessons.
enum SchoolDay {
    /// Weeks looked through, the current one included. Four reach across the longest
    /// break within a school year (two weeks of ferie).
    static let weeksSearched = 4

    /// The day on screen, with a sentence of explanation when it needs one.
    struct Shown: Equatable {
        let date: Date
        var note: String?
    }

    enum Search: Equatable {
        case found(Date)
        /// A week on the way is still being fetched.
        case checking
        /// A week on the way could not be fetched.
        case unavailable
        /// No lessons in any of the weeks searched.
        case nothing
    }

    static func next(after today: Date, plan: (Date) -> DayPlan) -> Search {
        let end = LibrusDate.addDays(7 * weeksSearched, to: LibrusDate.weekStart(of: today))
        var date = LibrusDate.addDays(1, to: LibrusDate.calendar.startOfDay(for: today))
        while date < end {
            switch plan(date) {
            case .known(let entries): if !entries.isEmpty { return .found(date) }
            case .checking: return .checking
            case .unavailable: return .unavailable
            }
            date = LibrusDate.addDays(1, to: date)
        }
        return .nothing
    }

    /// `plans`: one per child. A child whose plan could not be fetched doesn't hold
    /// the others back; one still being fetched does, so the day doesn't jump to and fro.
    static func shown(now: Date, plans: [(Date) -> DayPlan]) -> Shown {
        let today = LibrusDate.calendar.startOfDay(for: now)
        let todays = plans.map { $0(today) }
        let isTodayOver = todays.allSatisfy { plan in
            switch plan {
            case .checking: return false
            case .unavailable: return true
            case .known(let entries): return DayLessons(all: entries, on: today, now: now).isOver
            }
        }
        guard isTodayOver, !plans.isEmpty else { return Shown(date: today) }

        let searches = plans.map { next(after: today, plan: $0) }
        guard !searches.contains(.checking) else { return Shown(date: today) }

        // Notes speak for the whole family, so only a complete answer earns one.
        let isComplete = !searches.contains(.unavailable)
        let dates = searches.compactMap { search -> Date? in
            if case .found(let date) = search { return date }
            return nil
        }
        if let nearest = dates.min() {
            return Shown(date: nearest, note: isComplete ? breakNote(until: nearest, now: now) : nil)
        }
        if isComplete { return Shown(date: today, note: "W planie na najbliższe tygodnie nie ma lekcji.") }
        // With today's plan missing too, the cards already say what went wrong.
        let isTodayKnown = todays.contains { if case .known = $0 { return true } else { return false } }
        return Shown(date: today, note: isTodayKnown ? "Nie udało się pobrać planu na kolejne dni." : nil)
    }

    /// "Dziś", "Jutro", "W poniedziałek", and a plain date once a weekday could be
    /// taken for the wrong week.
    static func title(of day: Date, now: Date) -> String {
        switch LibrusDate.days(from: now, to: day) {
        case 0: return "Dziś"
        case 1: return "Jutro"
        case 2...6: return onWeekday[LibrusDate.calendar.component(.weekday, from: day) - 1]
        default: return day.formattedPL("d MMMM")
        }
    }

    private static let onWeekday = [
        "W niedzielę", "W poniedziałek", "We wtorek", "W środę", "W czwartek", "W piątek", "W sobotę",
    ]

    /// Said out loud when the day shown is further away than a weekend.
    static func breakNote(until day: Date, now: Date) -> String? {
        guard LibrusDate.days(from: now, to: day) > 3 else { return nil }
        return "Do \(LibrusDate.addDays(-1, to: day).formattedPL("d MMMM")) nie ma lekcji w planie."
    }
}
