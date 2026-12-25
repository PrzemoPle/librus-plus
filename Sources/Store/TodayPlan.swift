import Foundation

/// What the app can honestly say about today's lessons. "Dziś nie ma lekcji" is a
/// claim, so it takes a plan that was actually fetched.
enum TodayPlan: Equatable {
    /// This week is not on the phone yet; a request is running or about to.
    case checking
    /// This week is not on the phone and fetching it failed.
    case unavailable(String)
    /// The plan is known. `lessons` may well be empty.
    case known(TodayLessons)
}

/// Today's lessons at a given minute.
struct TodayLessons: Equatable {
    /// Everything in the plan, cancelled lessons included.
    let all: [TimetableEntry]
    var nowMinutes = LibrusDate.nowMinutesOfDay

    enum Headline: Equatable {
        case ongoing([TimetableEntry])
        case next([TimetableEntry])
        case finished
        case allCancelled
        case free
    }

    /// Lessons that take place — a cancelled one is never "now" or "next".
    private var held: [TimetableEntry] { all.filter { !$0.isCancelled } }

    /// Usually one lesson; more when the class is split into groups at that hour.
    var headline: Headline {
        let ongoing = held.filter { $0.isOngoing(nowMinutes: nowMinutes) }
        if !ongoing.isEmpty { return .ongoing(ongoing) }
        let upcoming = held.filter { $0.isUpcoming(nowMinutes: nowMinutes) }
        if let first = upcoming.first { return .next(upcoming.filter { $0.start == first.start }) }
        if !held.isEmpty { return .finished }
        return all.isEmpty ? .free : .allCancelled
    }

    /// The list under the headline: what is still ahead, cancelled lessons too, or
    /// the whole day once it is over.
    var listed: [TimetableEntry] {
        let ahead = all.filter {
            $0.isOngoing(nowMinutes: nowMinutes) || $0.isUpcoming(nowMinutes: nowMinutes)
        }
        return ahead.isEmpty ? all : ahead
    }
}
