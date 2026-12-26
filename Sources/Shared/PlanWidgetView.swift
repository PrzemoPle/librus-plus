import SwiftUI
import WidgetKit

/// The plan in every size a widget comes in. What it says is decided in `WidgetMoment`.
struct PlanWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: WidgetMoment

    var body: some View {
        content
            .widgetURL(moment.link)
            .containerBackground(.background, for: .widget)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline: Text(moment.line)
        case .accessoryRectangular: LockScreenPlan(moment: moment)
        case .systemSmall: HomeScreenPlan(moment: moment, size: .small)
        case .systemMedium: HomeScreenPlan(moment: moment, size: .medium)
        default: HomeScreenPlan(moment: moment, size: .large)
        }
    }
}

// MARK: - Home Screen

struct HomeScreenPlan: View {
    enum Size { case small, medium, large }

    let moment: WidgetMoment
    let size: Size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, headerGap)
            if case .lessons(let lessons, _) = moment.content {
                rows(lessons)
            } else if let message = moment.message {
                Text(message)
                    .font(size == .large ? .subheadline : .footnote)
                    .foregroundStyle(.quiet)
            }
            if let outdated = moment.outdatedText {
                Spacer(minLength: 4)
                Text(outdated)
                    .font(.footnote)
                    .foregroundStyle(Color.warning)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var headerGap: CGFloat {
        switch size {
        case .small: return 5
        case .medium: return 8
        case .large: return 14
        }
    }

    // MARK: Header

    @ViewBuilder private var header: some View {
        if size == .small {
            VStack(alignment: .leading, spacing: 1) {
                title
                if moment.name != nil || moment.hours != nil {
                    Text([moment.name, moment.hours].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                title
                if let name = moment.name {
                    Text(name).foregroundStyle(.quiet).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let hours = moment.hours {
                    Text(hours).monospacedDigit().foregroundStyle(.quiet).layoutPriority(1)
                }
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }

    private var title: some View {
        Text(moment.title)
            .font(size == .large ? .headline : .subheadline.weight(.semibold))
            .lineLimit(1)
            .layoutPriority(1)
            .widgetAccentable()
    }

    // MARK: Lessons

    /// As many whole rows as there is room for, whatever the phone and the text size.
    private func rows(_ lessons: [WidgetFeed.Lesson]) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach((1...lessons.count).reversed(), id: \.self) { count in
                VStack(alignment: .leading, spacing: size == .large ? 11 : 5) {
                    ForEach(lessons.prefix(count)) { lesson in
                        if size == .small {
                            LessonStack(lesson: lesson, isOngoing: moment.isOngoing(lesson))
                        } else {
                            LessonLine(lesson: lesson, isOngoing: moment.isOngoing(lesson))
                        }
                    }
                    if count < lessons.count, size == .large {
                        Text("i jeszcze \(lessons.count - count)").foregroundStyle(.quiet)
                    }
                }
            }
        }
        .font(size == .large ? .subheadline : .footnote)
    }
}

/// "8:55  Historia  zastępstwo"
private struct LessonLine: View {
    let lesson: WidgetFeed.Lesson
    let isOngoing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // The widest hour sets the column, so the subjects line up.
            Text("00:00").hidden()
                .overlay(alignment: .leading) { LessonClock(lesson: lesson, isOngoing: isOngoing) }
                .monospacedDigit()
            LessonSubject(lesson: lesson, isOngoing: isOngoing)
            Spacer(minLength: 2)
            LessonNote(lesson: lesson).layoutPriority(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spoken(isOngoing: isOngoing))
    }
}

/// The same in two lines: a small widget is too narrow for whole words side by side.
private struct LessonStack: View {
    let lesson: WidgetFeed.Lesson
    let isOngoing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LessonSubject(lesson: lesson, isOngoing: isOngoing).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                LessonClock(lesson: lesson, isOngoing: isOngoing)
                LessonNote(lesson: lesson)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spoken(isOngoing: isOngoing))
    }
}

private struct LessonClock: View {
    let lesson: WidgetFeed.Lesson
    let isOngoing: Bool

    var body: some View {
        Text(lesson.clock)
            .fontWeight(isOngoing ? .semibold : .regular)
            .foregroundStyle(isOngoing ? Color.brand : Color.quiet)
    }
}

private struct LessonSubject: View {
    let lesson: WidgetFeed.Lesson
    let isOngoing: Bool

    var body: some View {
        Text(lesson.subject)
            .fontWeight(isOngoing ? .semibold : .medium)
            .strikethrough(lesson.isCancelled)
            .foregroundStyle(lesson.isCancelled ? Color.quiet : Color.primary)
            .lineLimit(1)
    }
}

/// The change, or the room when nothing has changed.
private struct LessonNote: View {
    let lesson: WidgetFeed.Lesson

    var body: some View {
        if let change = lesson.change {
            Text(change == .room ? lesson.roomText ?? change.word : change.word)
                .fontWeight(.medium)
                .foregroundStyle(change == .cancelled ? Color.negative : Color.warning)
                .lineLimit(1)
        } else if let room = lesson.roomText {
            Text(room).foregroundStyle(.quiet).lineLimit(1)
        }
    }
}

// MARK: - Lock Screen

/// Three lines, in the one colour the Lock Screen allows.
struct LockScreenPlan: View {
    let moment: WidgetMoment

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ViewThatFits(in: .horizontal) {
                Text(heading(hours: moment.hours))
                Text(heading(hours: nil)).minimumScaleFactor(0.7)
            }
            .font(.headline)
            .lineLimit(1)
            .widgetAccentable()
            Group {
                if case .lessons(let lessons, _) = moment.content {
                    ForEach(lessons.prefix(2)) { lesson in line(lesson) }
                } else if let message = moment.message {
                    Text(message).lineLimit(2).minimumScaleFactor(0.8)
                }
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Zosia: dziś do 14:30"
    private func heading(hours: String?) -> String {
        let day = [moment.title, hours].compactMap { $0 }.joined(separator: " ")
        return moment.name.map { "\($0): \(day.lowercased())" } ?? day
    }

    private func line(_ lesson: WidgetFeed.Lesson) -> some View {
        HStack(spacing: 4) {
            Text("\(lesson.clock) \(lesson.subject)")
                .strikethrough(lesson.isCancelled)
                .lineLimit(1)
            if let change = lesson.change {
                Image(systemName: change.symbol).imageScale(.small)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spoken(isOngoing: moment.isOngoing(lesson)))
    }
}
