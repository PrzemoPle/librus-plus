import Foundation

/// What a widget shows at one moment. All of it is decided here and not in the view:
/// iOS draws the whole day ahead, and the tests can read what it is going to say.
struct WidgetMoment: Equatable {
    enum Content: Equatable {
        /// Lessons of that day which are not over yet, cancelled ones included. Never empty.
        case lessons([WidgetFeed.Lesson], on: Date)
        /// Today's lessons are over, and nothing is known about the days after.
        case finished
        /// The plan is known and there are no lessons up to and including that day.
        case free(until: Date)
        /// There is no plan on the phone for today.
        case unknown
    }

    let date: Date
    let login: String?
    let name: String?
    let content: Content
    /// "8:00–14:30", or "do 14:30" once the first lesson has started.
    let hours: String?
    /// When the plan was fetched, once that is more than a day ago.
    let outdatedSince: Date?

    fileprivate static let freshFor: TimeInterval = 24 * 60 * 60

    init(child: WidgetFeed.Child?, at date: Date) {
        self.date = date
        // A plan left by an old build carries no login, sometimes no name either.
        login = child.flatMap { $0.login.isEmpty ? nil : $0.login }
        name = child.flatMap { $0.name.isEmpty ? nil : $0.name }
        outdatedSince = child?.updated.flatMap { date.timeIntervalSince($0) >= Self.freshFor ? $0 : nil }

        let today = LibrusDate.calendar.startOfDay(for: date)
        let ahead = (child?.days ?? []).filter { $0.date >= today }
        for day in ahead {
            let minute = day.date == today ? LibrusDate.minutes(of: date) : nil
            let left = day.lessons(after: minute)
            guard !left.isEmpty else { continue }
            content = .lessons(left, on: day.date)
            hours = day.hours(at: minute)
            return
        }
        hours = nil
        if let last = ahead.last {
            content = last.date == today && !last.lessons.isEmpty ? .finished : .free(until: last.date)
        } else {
            content = .unknown
        }
    }

    /// Everything the widget will show from now on, one entry per change.
    static func timeline(of child: WidgetFeed.Child?, from now: Date) -> [WidgetMoment] {
        ([now] + (child?.changes(after: now) ?? [])).map { WidgetMoment(child: child, at: $0) }
    }
}

// MARK: - Words

extension WidgetMoment {
    /// "Dziś", "Jutro", "Poniedziałek", and the date itself when it is further away.
    var title: String {
        switch content {
        case .lessons(_, let day):
            switch LibrusDate.days(from: date, to: day) {
            case 0: return "Dziś"
            case 1: return "Jutro"
            case 2...6: return day.weekdayName.prefix(1).uppercased() + day.weekdayName.dropFirst()
            default: return day.formattedPL("d MMMM")
            }
        case .finished: return "Dziś"
        case .free: return "Bez lekcji"
        case .unknown: return "Plan lekcji"
        }
    }

    /// Said instead of the lessons when there are none to show.
    var message: String? {
        switch content {
        case .lessons: return nil
        case .finished: return "Lekcje skończone"
        case .free(let day) where LibrusDate.isSameDay(day, date): return "Dziś nie ma lekcji"
        case .free(let day): return "Nie ma lekcji do \(day.formattedPL("d MMMM"))"
        case .unknown: return "Otwórz Dzienniczek, żeby pobrać plan"
        }
    }

    var outdatedText: String? {
        outdatedSince.map { "Stan z \($0.formattedPL("d MMMM"))" }
    }

    /// The single line above the clock on the Lock Screen.
    var line: String {
        let who = name.map { "\($0): " } ?? ""
        switch content {
        case .finished: return who + "lekcje skończone"
        case .free: return who + "bez lekcji"
        case .unknown: return who + "brak planu"
        case .lessons(let lessons, let day):
            let held = lessons.filter { !$0.isCancelled }
            guard let first = held.first else { return who + "lekcje odwołane" }
            guard LibrusDate.isSameDay(day, date) else { return who + "\(title.lowercased()) od \(first.clock)" }
            let now = LibrusDate.minutes(of: date)
            if let next = held.first(where: { ($0.startMinutes ?? 0) > now }) {
                return who + "\(next.clock) \(next.subject)"
            }
            return who + (hours ?? first.subject)
        }
    }

    func isOngoing(_ lesson: WidgetFeed.Lesson) -> Bool {
        guard case .lessons(_, let day) = content, LibrusDate.isSameDay(day, date), !lesson.isCancelled,
              let start = lesson.startMinutes, let end = lesson.endMinutes else { return false }
        return (start..<max(start, end)).contains(LibrusDate.minutes(of: date))
    }
}

extension WidgetFeed.Lesson {
    /// What is different about a lesson, the most important thing first.
    enum Change {
        case cancelled, moved, substitution, room

        var word: String {
            switch self {
            case .cancelled: return "odwołana"
            case .moved: return "przeniesiona"
            case .substitution: return "zastępstwo"
            case .room: return "zmiana sali"
            }
        }

        /// The same symbols as in the app.
        var symbol: String {
            switch self {
            case .cancelled: return "xmark.circle.fill"
            case .moved: return "arrow.turn.up.right"
            case .substitution: return "arrow.triangle.2.circlepath"
            case .room: return "arrow.left.arrow.right"
            }
        }
    }

    var startMinutes: Int? { LibrusDate.minutesOfDay(start) }
    var endMinutes: Int? { LibrusDate.minutesOfDay(end) }

    /// "8:55"
    var clock: String { startMinutes.map(LibrusDate.clock) ?? start }

    var roomText: String? { room.flatMap { $0.isEmpty ? nil : RoomLabel.text($0) } }

    var change: Change? {
        if isCancelled { return .cancelled }
        if isMoved == true { return .moved }
        if isSubstitution { return .substitution }
        return roomChanged ? .room : nil
    }

    /// The whole row for VoiceOver.
    func spoken(isOngoing: Bool) -> String {
        [subject, isOngoing ? "trwa teraz" : clock, change?.word, isCancelled ? nil : roomText]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - The day as it passes

private extension WidgetFeed.Day {
    /// `minute` is nil for a day still ahead. A cancelled lesson at the end of the day
    /// does not keep it going, unless nothing else was planned.
    func lessons(after minute: Int?) -> [WidgetFeed.Lesson] {
        guard let minute else { return lessons }
        let held = lessons.filter { !$0.isCancelled }
        guard let end = (held.isEmpty ? lessons : held).compactMap(\.endMinutes).max(), minute < end else { return [] }
        return lessons.filter { ($0.endMinutes ?? 0) > minute }
    }

    func hours(at minute: Int?) -> String? {
        let held = lessons.filter { !$0.isCancelled }
        guard let start = held.compactMap(\.startMinutes).min(),
              let end = held.compactMap(\.endMinutes).max() else { return nil }
        if let minute, minute >= start { return "do \(LibrusDate.clock(end))" }
        return "\(LibrusDate.clock(start))–\(LibrusDate.clock(end))"
    }
}

private extension WidgetFeed.Child {
    /// Two or three school days. The timeline is made anew every day, and iOS draws
    /// every entry in advance within the little memory a widget has.
    static let limit = 40

    /// Lessons that start and end, days that turn into "Jutro" and "Dziś", and the
    /// moment the plan gets old.
    func changes(after now: Date) -> [Date] {
        var moments = Set(days.map(\.date))
        if let last = days.last { moments.insert(LibrusDate.addDays(1, to: last.date)) }
        for day in days {
            for minute in day.lessons.flatMap({ [$0.startMinutes, $0.endMinutes] }).compactMap({ $0 }) {
                if let moment = LibrusDate.calendar.date(bySettingHour: minute / 60, minute: minute % 60,
                                                         second: 0, of: day.date) { moments.insert(moment) }
            }
        }
        if let updated { moments.insert(updated.addingTimeInterval(WidgetMoment.freshFor)) }
        return Array(moments.filter { $0 > now }.sorted().prefix(Self.limit))
    }
}
