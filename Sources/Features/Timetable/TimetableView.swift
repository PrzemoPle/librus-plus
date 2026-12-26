import SwiftUI
import Foundation

struct TimetableView: View {
    @Environment(DataRepository.self) private var repo
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Column with the lesson number and hours.
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 46

    /// Kept in `AppState` so the same week stays on screen when switching children.
    private var weekStart: Date { app.timetableWeekStart }
    @State private var jumpTick = 0
    @State private var selection: LessonSelection?

    /// A tapped lesson plus the day it belongs to — the entry alone has no date.
    struct LessonSelection: Identifiable {
        let entry: TimetableEntry
        let date: Date
        var id: String { entry.id }
    }

    private var weekKey: String { LibrusDate.ymdString(weekStart) }
    private var days: [TimetableDay] { repo.timetableWeeks[weekKey] ?? [] }
    private var isCurrentWeek: Bool { LibrusDate.isSameDay(weekStart, LibrusDate.weekStart()) }

    /// `id` of the card to scroll to: the day tapped on the Pulpit, otherwise today.
    /// Nil when the shown week contains neither.
    private var targetID: Date? {
        let wanted = app.focusedDay ?? Date()
        return days.first { LibrusDate.isSameDay($0.date, wanted) }?.date
    }

    var body: some View {
        VStack(spacing: 0) {
            weekSwitcher
            Divider().opacity(0.5)

            if days.isEmpty {
                if let error = repo.timetableErrors[weekKey], !repo.loadingWeeks.contains(weekKey) {
                    VStack {
                        ErrorBanner(message: error) { Task { await load() } }
                            .padding(Theme.Space.lg)
                        Spacer()
                    }
                } else if repo.timetableWeeks[weekKey] == nil {
                    ProgressView().frame(maxHeight: .infinity)
                } else {
                    EmptyStateView(systemImage: "calendar", title: "Brak planu",
                                   message: "Dla tego tygodnia nie ma danych.")
                        .frame(maxHeight: .infinity)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: Theme.Space.lg) {
                            if let warning = repo.timetableWarning(weekStart: weekStart) {
                                ErrorBanner(message: warning) { Task { await load() } }
                            }
                            ForEach(days) { day in
                                dayCard(day).id(day.date)
                            }
                        }
                        .padding(Theme.Space.lg)
                    }
                    // The week header has its own swipe (previous / next week), so
                    // the child swipe covers only the lesson list.
                    .childSwipe()
                    .onAppear { jump(proxy, animated: false) }
                    .onChange(of: weekKey) { jump(proxy, animated: false) }
                    .onChange(of: days.count) { jump(proxy, animated: false) }
                    .onChange(of: jumpTick) { jump(proxy, animated: true) }
                    .onChange(of: app.focusedDay) { _, day in
                        if day != nil { jump(proxy, animated: false) }
                    }
                }
            }
        }
        .screenBackground()
        .navigationTitle("Plan lekcji")
        .navigationBarTitleDisplayMode(.inline)
        .childSwitcher()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Dziś") {
                    Haptics.tap()
                    app.focusedDay = nil
                    withAnimation(Theme.Motion.standard) { app.timetableWeekStart = LibrusDate.weekStart() }
                    jumpTick &+= 1
                }
            }
        }
        .task(id: weekKey) { await repo.loadTimetableIfStale(weekStart: weekStart) }
        .refreshable { await load() }
        .onDisappear { repo.markTimetableChangesSeen() }
        .sheet(item: $selection) { picked in
            LessonDetailView(entry: picked.entry, date: picked.date)
        }
    }

    private func jump(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = targetID else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            // Cleared only here: opening another week from the Pulpit triggers several
            // jumps at once and all of them have to agree on the day.
            app.focusedDay = nil
            if animated {
                withAnimation(Theme.Motion.standard) { proxy.scrollTo(id, anchor: .top) }
            } else {
                proxy.scrollTo(id, anchor: .top)
            }
        }
    }

    private var weekSwitcher: some View {
        HStack {
            Button { shift(-7) } label: {
                Image(systemName: "chevron.left").font(.body.weight(.semibold))
            }
            .frame(width: 44, height: 44)
            .glassControlStyle()
            .accessibilityLabel("Poprzedni tydzień")

            Spacer()
            VStack(spacing: 1) {
                Text("\(weekStart.dayMonthShort) – \(LibrusDate.addDays(6, to: weekStart).dayMonthShort)")
                    .font(.subheadline.weight(.semibold))
                if isCurrentWeek {
                    Text("bieżący tydzień").font(.footnote).foregroundStyle(.quiet)
                }
            }
            Spacer()

            Button { shift(7) } label: {
                Image(systemName: "chevron.right").font(.body.weight(.semibold))
            }
            .frame(width: 44, height: 44)
            .glassControlStyle()
            .accessibilityLabel("Następny tydzień")
        }
        .padding(.horizontal, Theme.Space.sm)
        .padding(.vertical, Theme.Space.xs)
        // Swipe the switcher itself — attaching this to the scroll area below would
        // fight the vertical scroll gesture.
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if value.translation.width < -40 { shift(7) }
                    else if value.translation.width > 40 { shift(-7) }
                }
        )
    }

    private func dayCard(_ day: TimetableDay) -> some View {
        let isToday = LibrusDate.isSameDay(day.date, Date())
        return Card(padding: Theme.Space.md) {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                LineOrStack {
                    Text(day.date.weekdayName.capitalized)
                        .font(.subheadline.weight(.semibold))
                    Text(day.date.dayMonthShort)
                        .font(.footnote).foregroundStyle(.quiet)
                } trailing: {
                    if isToday { TintBadge("dziś") }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                if day.entries.isEmpty {
                    Text("Brak lekcji").font(.subheadline).foregroundStyle(.quiet)
                        .padding(.vertical, Theme.Space.xs)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(day.entries.enumerated()), id: \.element.id) { idx, entry in
                            Button {
                                Haptics.tap()
                                selection = LessonSelection(entry: entry, date: day.date)
                            } label: {
                                LessonRow(entry: entry, timeWidth: timeWidth,
                                          highlight: isToday && entry.isOngoing())
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < day.entries.count - 1 {
                                Divider()
                                    .padding(.leading, typeSize.isAccessibilitySize ? 0 : timeWidth + Theme.Space.md)
                                    .opacity(0.4)
                            }
                        }
                    }
                }
            }
        }
    }

    private func shift(_ d: Int) {
        Haptics.selection()
        app.focusedDay = nil
        withAnimation(Theme.Motion.standard) { app.timetableWeekStart = LibrusDate.addDays(d, to: weekStart) }
    }

    private func load() async {
        await repo.loadTimetable(weekStart: weekStart)
    }
}

struct LessonRow: View {
    @Environment(SubjectColors.self) private var subjectColors
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: TimetableEntry
    let timeWidth: CGFloat
    var highlight: Bool = false

    /// Optional user-picked colour; the ongoing lesson keeps the accent.
    private var subjectColor: Color? {
        highlight ? nil : subjectColors.color(for: entry.subject)
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // The hours above the lesson leave the whole width to its name.
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
                        number
                        hours("\(entry.start)–\(entry.end)")
                    }
                    details
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: Theme.Space.md) {
                    VStack(spacing: 1) {
                        number
                        hours(entry.start)
                        hours(entry.end)
                    }
                    .frame(width: timeWidth)

                    Rectangle()
                        .fill(highlight ? AnyShapeStyle(.tint) : AnyShapeStyle(subjectColor ?? Color.clear))
                        .frame(width: 3)
                        .clipShape(Capsule())

                    details
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Spoken.lesson(entry, isOngoing: highlight))
    }

    private var number: some View {
        Text("\(entry.lessonNo)")
            .font(.headline.weight(.bold))
            .fontDesign(.rounded)
            .foregroundStyle(highlight ? AnyShapeStyle(.tint) : AnyShapeStyle(subjectColor ?? Color.primary))
    }

    private func hours(_ text: String) -> some View {
        Text(text).font(.footnote.monospacedDigit()).foregroundStyle(.quiet)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.subject)
                .font(.callout.weight(.medium))
                .strikethrough(entry.isCancelled)
                .foregroundStyle(entry.isCancelled ? Color.quiet : Color.primary)
            LineOrStack {
                if let teacher = entry.teacher { Text(teacher) }
                if let room = entry.roomText {
                    Text(room)
                        .fontWeight(entry.roomChanged ? .semibold : .regular)
                        .foregroundStyle(entry.roomChanged ? Color.warning : Color.quiet)
                }
            }
            .font(.footnote)
            .foregroundStyle(.quiet)

            if let change = entry.change { label(change) }
        }
    }

    /// What happened, and below it what the plan had: on one line the previous teacher
    /// was cut off or read as the substitute.
    private func label(_ change: TimetableEntry.Change) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                Image(systemName: change.systemImage)
                Text(change.title)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(change.tint)
            if let planned = entry.planned { Text(planned).font(.footnote) }
        }
        .padding(.horizontal, Theme.Space.sm).padding(.vertical, Theme.Space.xs)
        .background(change.tint.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
    }
}

private extension TimetableEntry.Change {
    var systemImage: String {
        switch self {
        case .cancelled: return "xmark.circle.fill"
        case .moved: return "arrow.turn.up.right"
        case .substitution: return "arrow.triangle.2.circlepath"
        }
    }

    var tint: Color {
        switch self {
        case .cancelled: return .negative
        case .moved: return .info
        case .substitution: return .warning
        }
    }
}

// MARK: - Lesson detail

/// Everything Librus knows about one slot — the row itself only has room for a summary.
struct LessonDetailView: View {
    let entry: TimetableEntry
    let date: Date

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KeyValueRow(key: "Przedmiot", value: entry.subject)
                    KeyValueRow(key: "Lekcja", value: "\(entry.lessonNo)")
                    KeyValueRow(key: "Godziny", value: "\(entry.start) – \(entry.end)")
                    KeyValueRow(key: "Dzień", value: "\(date.weekdayName.capitalized), \(date.dayMonthYear)")
                    if let minutes = length {
                        KeyValueRow(key: "Czas trwania", value: "\(minutes) min")
                    }
                }

                if entry.teacher != nil || entry.classroom != nil {
                    Section {
                        if let teacher = entry.teacher {
                            KeyValueRow(key: "Nauczyciel", value: teacher)
                        }
                        if let room = entry.classroom {
                            KeyValueRow(key: "Sala", value: room)
                        }
                    }
                }

                if entry.change != nil || entry.roomChanged {
                    Section("Zmiany") {
                        if let change = entry.change {
                            Label(change.title, systemImage: change.systemImage)
                                .foregroundStyle(change.tint)
                        }
                        if entry.roomChanged {
                            Label("Zmiana sali", systemImage: "arrow.left.arrow.right")
                                .foregroundStyle(Color.warning)
                        }
                        if let orgDate = entry.originalDate {
                            KeyValueRow(key: "Pierwotny termin",
                                        value: "\(orgDate.weekdayName.capitalized), \(orgDate.dayMonthYear)")
                        }
                        if let subject = entry.originalSubject {
                            KeyValueRow(key: "Pierwotny przedmiot", value: subject)
                        }
                        if let teacher = entry.originalTeacher {
                            KeyValueRow(key: "Pierwotny nauczyciel", value: teacher)
                        }
                        if entry.roomChanged, let room = entry.originalClassroom {
                            KeyValueRow(key: "Pierwotna sala", value: room)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.appGroupedBackground.ignoresSafeArea())
            .navigationTitle(entry.subject)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gotowe") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var length: Int? {
        guard let s = entry.startMinutes, let e = entry.endMinutes, e > s else { return nil }
        return e - s
    }
}
