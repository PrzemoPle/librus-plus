import SwiftUI

struct DashboardView: View {
    @Environment(DataRepository.self) private var repo
    @Environment(AppState.self) private var app
    @Environment(TabLayout.self) private var layout

    /// A screen opened from a card when it has no tab of its own to jump to.
    @State private var pushed: MainTab?

    private var recentGrades: [GradeItem] {
        repo.subjectGrades.flatMap(\.grades)
            .filter { $0.kind == .normal }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .prefix(6).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.lg) {
                if let problem = repo.lastError ?? repo.syncWarning {
                    ErrorBanner(message: problem) { Task { await refresh() } }
                }

                nowCard
                todayCard
                if !recentGrades.isEmpty { recentGradesCard }
                nextEventCard
                countersRow

                if let sync = repo.lastSync {
                    Text("Zsynchronizowano \(sync.formattedPL("d MMM, HH:mm"))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.xs)
                }
            }
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle(repo.studentName.isEmpty ? "Pulpit" : repo.studentName)
        .navigationBarTitleDisplayMode(.large)
        .toolbar { TodayToolbarItem(isRefreshing: repo.isRefreshing) }
        .childSwitcher()
        .childSwipe()
        .navigationDestination(item: $pushed) { tab in
            TabRoot(tab: tab)
        }
        .refreshable { await refresh() }
        .task { await repo.refreshAllIfStale(week: app.timetableWeekStart) }
    }

    private func refresh() async {
        await repo.refreshAll(week: app.timetableWeekStart)
    }

    /// Jumps to the screen's own tab when it sits in the bar; pushes it here when
    /// the user has moved it under Więcej.
    private func open(_ tab: MainTab) {
        Haptics.tap()
        if layout.contains(tab) {
            app.selectedTab = tab
        } else {
            pushed = tab
        }
    }

    // MARK: Now / next

    private var nowCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                if let className = repo.schoolYear.className {
                    Text("Klasa \(className) · semestr \(repo.currentSemester)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                // Ticks every minute so the countdown updates and the card rolls
                // over from "Teraz" → "Następna" → "zakończone" on its own.
                TimelineView(.everyMinute) { _ in
                    now
                }
            }
        }
    }

    @ViewBuilder private var now: some View {
        switch repo.todayPlan {
        case .checking:
            headline("Sprawdzam plan…") { ProgressView() }
        case .unavailable(let error):
            // With no connection the banner above already says why and offers a retry.
            let isInBanner = error == repo.lastError
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                headline("Nie udało się pobrać planu", detail: isInBanner ? nil : error) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
                }
                if !isInBanner {
                    Button("Spróbuj ponownie") {
                        Task { await repo.loadTimetable(weekStart: LibrusDate.weekStart()) }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
        case .known(let today):
            switch today.headline {
            case .ongoing(let lessons): ongoingHeadlines(lessons)
            case .next(let lessons): nextHeadlines(lessons)
            case .finished: dayOff("Lekcje na dziś zakończone")
            case .allCancelled: dayOff("Wszystkie lekcje na dziś odwołane")
            case .free: dayOff("Dziś nie ma lekcji")
            }
        }
    }

    /// More than one lesson only when the class is split into groups at that hour.
    private func ongoingHeadlines(_ lessons: [TimetableEntry]) -> some View {
        let nowSec = LibrusDate.nowSecondsOfDay
        return ForEach(lessons) { lesson in
            lessonHeadline(
                kicker: "Teraz · do \(lesson.end)", lesson: lesson, accent: true,
                countdown: lesson.endMinutes.map {
                    Countdown(minutesLeft: minutesCeil($0 * 60 - nowSec), caption: "do końca")
                }
            )
        }
    }

    private func nextHeadlines(_ lessons: [TimetableEntry]) -> some View {
        let nowSec = LibrusDate.nowSecondsOfDay
        return ForEach(lessons) { lesson in
            let startsIn = (lesson.startMinutes ?? 0) * 60 - nowSec
            lessonHeadline(
                kicker: "Następna · \(lesson.start)", lesson: lesson, accent: false,
                countdown: lesson.startMinutes != nil && startsIn <= 90 * 60
                    ? Countdown(minutesLeft: minutesCeil(startsIn), caption: "do startu")
                    : nil
            )
        }
    }

    private func dayOff(_ title: String) -> some View {
        headline(title, detail: "Miłego dnia") {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
        }
    }

    private func headline<Icon: View>(
        _ title: String, detail: String? = nil, @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(spacing: Theme.Space.md) {
            icon().font(.title)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    /// Seconds → whole minutes, rounded up, never negative.
    private func minutesCeil(_ seconds: Int) -> Int { max(0, (seconds + 59) / 60) }

    private func lessonHeadline(
        kicker: String, lesson: TimetableEntry, accent: Bool, countdown: Countdown? = nil
    ) -> some View {
        HStack(spacing: Theme.Space.md) {
            RoundedRectangle(cornerRadius: 3)
                .fill(accent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.appHairline))
                .frame(width: 4)
                .frame(maxHeight: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(kicker)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
                Text(lesson.subject)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: Theme.Space.sm) {
                    if let change = Self.change(in: lesson) {
                        Text(change.label).fontWeight(.semibold).foregroundStyle(change.color)
                    }
                    if let t = lesson.teacher { Text(t) }
                    if let r = lesson.classroom {
                        Text(lesson.roomChanged ? "→ \(RoomLabel.text(r))" : RoomLabel.text(r))
                            .foregroundStyle(lesson.roomChanged ? Color.warning : .secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Space.sm)
            countdown
        }
    }

    /// Trailing minutes-remaining readout on the "now" card.
    private struct Countdown: View {
        let minutesLeft: Int
        let caption: String

        var body: some View {
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(minutesLeft) min")
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.tint)
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Today's plan

    /// The whole card is one button: it opens the timetable on today's week.
    private var todayCard: some View {
        Button {
            app.timetableWeekStart = LibrusDate.defaultTimetableWeekStart()
            open(.timetable)
        } label: {
            todayCardContent
        }
        .buttonStyle(.plain)
        .accessibilityHint("Otwiera plan lekcji")
    }

    private var todayCardContent: some View {
        SectionCard("Plan na dziś", systemImage: "calendar") {
            HStack(spacing: 2) {
                Text("Cały tydzień")
                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tint)
        } content: {
            switch repo.todayPlan {
            case .checking: planNote("Plan jeszcze się wczytuje.")
            case .unavailable: planNote("Planu na dziś nie udało się pobrać.")
            case .known(let today) where today.all.isEmpty: planNote("Brak lekcji w planie na dziś.")
            case .known:
                // Same minute tick as the "now" card, so the list drops finished
                // lessons and re-highlights the current one without a refresh.
                TimelineView(.everyMinute) { _ in
                    lessonList
                }
            }
            if let warning = repo.timetableWarning(weekStart: LibrusDate.weekStart()) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.warning)
            }
        }
        .contentShape(Rectangle())
    }

    private func planNote(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary)
    }

    @ViewBuilder private var lessonList: some View {
        if case .known(let today) = repo.todayPlan {
            VStack(spacing: Theme.Space.sm) {
                ForEach(today.listed) { lessonRow($0) }
            }
        }
    }

    private func lessonRow(_ entry: TimetableEntry) -> some View {
        let ongoing = entry.isOngoing() && !entry.isCancelled
        return HStack(spacing: Theme.Space.md) {
            Text(entry.start)
                .font(.callout.monospacedDigit())
                .fontWeight(ongoing ? .semibold : .regular)
                .foregroundStyle(ongoing ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
                .frame(minWidth: 46, alignment: .leading)
            SubjectDot(subject: entry.subject)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.subject)
                    .font(.callout)
                    .fontWeight(ongoing ? .medium : .regular)
                    .strikethrough(entry.isCancelled)
                    .foregroundStyle(entry.isCancelled ? .secondary : .primary)
                if let change = Self.change(in: entry) {
                    Text(change.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(change.color)
                }
            }
            Spacer(minLength: Theme.Space.sm)
            if !entry.isCancelled, let r = entry.classroom {
                if entry.roomChanged {
                    Chip(text: "→ \(r)", tint: .warning)
                } else {
                    Text(r).font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func change(in entry: TimetableEntry) -> (label: String, color: Color)? {
        if entry.isCancelled { return ("Odwołana", .negative) }
        if entry.isMoved { return ("Przeniesiona", .info) }
        if entry.isSubstitution { return ("Zastępstwo", .warning) }
        return nil
    }

    // MARK: Recent grades

    private var recentGradesCard: some View {
        SectionCard("Najnowsze oceny", systemImage: "checkmark.seal") {
            NavigationLink {
                GradesView()
            } label: {
                Text("Wszystkie").font(.caption.weight(.semibold))
            }
        } content: {
            VStack(spacing: Theme.Space.sm) {
                ForEach(recentGrades) { grade in
                    NavigationLink { GradeDetailView(grade: grade) } label: {
                        HStack(spacing: Theme.Space.md) {
                            Pill(text: grade.raw, color: gradeColor(for: grade.value))
                                .frame(minWidth: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: Theme.Space.xs) {
                                    Text(grade.subjectName).font(.callout).lineLimit(1)
                                    if repo.isGradeUnseen(grade) { NewBadge() }
                                }
                                HStack(spacing: Theme.Space.sm) {
                                    if !grade.categoryName.isEmpty { Text(grade.categoryName).lineLimit(1) }
                                    if grade.weight > 0 { Text("waga \(GradeMath.formatShort(grade.weight))") }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: Theme.Space.sm)
                            if let date = grade.date {
                                Text(date.dayMonthShort).font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Next event

    /// Opens Terminarz scrolled to this very entry.
    @ViewBuilder private var nextEventCard: some View {
        if let ev = repo.nextEvent {
            Button {
                app.focusedEventID = ev.id
                open(.events)
            } label: {
                Card {
                    HStack(spacing: Theme.Space.md) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.title3)
                            .foregroundStyle(Color.warning)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Najbliższy wpis w terminarzu")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(ev.content.isEmpty ? (ev.category ?? "wydarzenie") : ev.content)
                                .font(.callout.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            HStack(spacing: Theme.Space.sm) {
                                if let subject = ev.subject { Text(subject) }
                                if let date = ev.date { Text(date.dayMonthShort) }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Otwiera ten wpis w terminarzu")
        }
    }

    // MARK: Counters

    private var countersRow: some View {
        HStack(spacing: Theme.Space.md) {
            NavigationLink {
                AnnouncementsView()
            } label: {
                StatTile(value: Self.count(repo.unreadAnnouncementCount, of: repo.announcements,
                                           ifEmpty: repo.emptyReason(for: .announcements)),
                         label: "Ogłoszenia",
                         color: .accentColor, systemImage: "megaphone.fill")
            }
            NavigationLink {
                MessagesView()
            } label: {
                StatTile(value: Self.count(repo.unreadMessageCount, of: repo.messagesInbox,
                                           ifEmpty: repo.emptyReason(for: .received)),
                         label: "Wiadomości",
                         color: .accentColor, systemImage: "envelope.fill")
            }
        }
        .buttonStyle(.plain)
    }

    /// "0 nowych" is a claim too — a dash until the list was really fetched.
    private static func count<Item>(_ unread: Int, of all: [Item], ifEmpty reason: EmptyReason) -> String {
        all.isEmpty && reason != .known ? "–" : "\(unread)"
    }
}

/// Today's date in the top-right corner of the dashboard.
///
/// It is information, not a control, so on iOS 26 it opts out of the glass capsule
/// toolbar items get by default. `fixedSize` matters: without it the bar hands the
/// item a sliver of width and the text truncates to "piątek, 1…".
private struct TodayToolbarItem: ToolbarContent {
    let isRefreshing: Bool

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarTrailing) { label }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { label }
        }
    }

    private var label: some View {
        HStack(spacing: Theme.Space.sm) {
            if isRefreshing { ProgressView() }
            // Ticks, so the date rolls over at midnight without a relaunch.
            TimelineView(.everyMinute) { context in
                Text(context.date.formattedPL("EEEE, d MMM"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
