import WidgetKit
import SwiftUI

struct PlanEntry: TimelineEntry {
    let moment: WidgetMoment
    var date: Date { moment.date }
}

extension PlanEntry {
    /// `login` nil means the child selected in the app.
    static func current(_ login: String?, now: Date = Date()) -> PlanEntry {
        PlanEntry(moment: WidgetMoment(child: SharedStore.load().child(login), at: now))
    }

    /// For the widget gallery. An invented child when there is no plan to show yet.
    static func preview(_ login: String?) -> PlanEntry {
        let entry = current(login)
        return entry.moment.content == .unknown ? .sample : entry
    }

    static func timeline(_ login: String?, now: Date = Date()) -> Timeline<PlanEntry> {
        let entries = WidgetMoment.timeline(of: SharedStore.load().child(login), from: now).map(PlanEntry.init)
        // The app reloads the widgets whenever it has a newer plan. The daily reload
        // only carries the timeline further.
        let tomorrow = LibrusDate.addDays(1, to: LibrusDate.calendar.startOfDay(for: now))
        return Timeline(entries: entries, policy: .after(tomorrow))
    }

    static let sample: PlanEntry = {
        let day = LibrusDate.today
        let lessons = [
            WidgetFeed.Lesson(id: "1", lessonNo: 1, start: "08:00", end: "08:45", subject: "Matematyka", room: "12"),
            WidgetFeed.Lesson(id: "2", lessonNo: 2, start: "08:55", end: "09:40", subject: "Historia", room: "8",
                              isSubstitution: true),
            WidgetFeed.Lesson(id: "3", lessonNo: 3, start: "09:50", end: "10:35", subject: "WF", room: "sala gimn.",
                              isCancelled: true),
            WidgetFeed.Lesson(id: "4", lessonNo: 4, start: "10:50", end: "11:35", subject: "Język polski", room: "21"),
        ]
        let child = WidgetFeed.Child(login: "", name: "Zosia", days: [.init(date: day, lessons: lessons)])
        return PlanEntry(moment: WidgetMoment(child: child, at: day))
    }()
}

/// Follows the child selected in the app. Its kind stays as it was: iOS freezes the
/// widgets already on Home Screens when theirs becomes configurable, so the choice of
/// a child is a widget of its own, `ChildTimetableWidget`.
struct TimetableWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MojLibrusTimetable", provider: SelectedChildProvider()) { entry in
            PlanWidgetView(moment: entry.moment)
        }
        .configurationDisplayName("Plan jak w aplikacji")
        .description("Lekcje dziecka wybranego teraz w aplikacji.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct SelectedChildProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlanEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (PlanEntry) -> Void) {
        completion(context.isPreview ? .preview(nil) : .current(nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlanEntry>) -> Void) {
        completion(PlanEntry.timeline(nil))
    }
}
