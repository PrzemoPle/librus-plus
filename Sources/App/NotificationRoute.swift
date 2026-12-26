import Foundation
import Observation

/// Where a tap on a notification leads: a screen of one child. Travels with the
/// notification as its `userInfo`.
struct NotificationRoute: Equatable {
    /// Synergia login of the child.
    let child: String
    let target: PulpitTarget
}

extension NotificationRoute {
    private enum Key {
        static let child = "child"
        static let screen = "screen"
        static let message = "message"
        static let day = "day"
    }

    var userInfo: [String: Any] {
        var info: [String: Any] = [Key.child: child, Key.screen: target.tab.rawValue]
        switch target {
        case .message(let id): info[Key.message] = id
        case .plan(let day): info[Key.day] = LibrusDate.ymdString(day)
        case .event, .list: break
        }
        return info
    }

    /// nil for a notification that leads nowhere in particular: the test one, or one
    /// planted by a build before 1.5.0.
    init?(userInfo: [AnyHashable: Any]) {
        guard let child = userInfo[Key.child] as? String,
              let tab = (userInfo[Key.screen] as? String).flatMap(MainTab.init(rawValue:)) else { return nil }
        self.child = child
        if let id = userInfo[Key.message] as? Int {
            target = .message(id: id)
        } else if let day = LibrusDate.fromYMD(userInfo[Key.day] as? String) {
            target = .plan(day: day)
        } else {
            target = .list(tab)
        }
    }
}

extension NotificationRoute {
    /// The plan a widget opens: the day it shows, or just Plan when it shows none.
    init?(url: URL) {
        guard let link = WidgetLink(url: url) else { return nil }
        child = link.child
        target = link.day.map { .plan(day: $0) } ?? .list(.timetable)
    }
}

/// The notification or widget just tapped, on its way from iOS to the screens. It can
/// arrive before the app knows who is logged in, so it waits here.
@MainActor
@Observable
final class TappedNotification {
    static let shared = TappedNotification()
    var route: NotificationRoute?
}
