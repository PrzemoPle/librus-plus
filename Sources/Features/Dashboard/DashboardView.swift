import SwiftUI

/// The family's day on one screen: every child's lessons, what waits to be read, new
/// grades and what is coming. The only screen that doesn't belong to one child, so it
/// has no child switcher; what is tapped decides whose Plan or Terminarz opens.
struct DashboardView: View {
    @Environment(AppState.self) private var app
    @Environment(TabLayout.self) private var layout

    /// Held by value: a row leaves the list as soon as its item has been read.
    @State private var detail: Detail?

    private enum Detail: Hashable {
        case unread(UnreadItem)
        case grade(GradeItem, of: AccountSummary)
    }

    private static let upcomingLimit = 3

    var body: some View {
        @Bindable var app = app
        // Every minute, because lessons end, "Dziś" turns into "Jutro" and midnight
        // passes while the phone lies on the table.
        TimelineView(.everyMinute) { context in
            screen(now: context.date)
        }
        .navigationDestination(item: $detail) { detail in
            switch detail {
            case .unread(let item):
                UnreadDetailView(item: item)
            case .grade(let grade, let account):
                GradeDetailView(grade: grade)
                    .onAppear { app.repository(of: account)?.markGradeSeen(grade) }
            }
        }
        .navigationDestination(item: $app.openedFromPulpit) { TabRoot(tab: $0) }
    }

    private func screen(now: Date) -> some View {
        let shown = SchoolDay.shown(now: now, plans: app.family.map { repo in { repo.dayPlan(on: $0) } })
        return ScrollView {
            VStack(spacing: Theme.Space.lg) {
                if let problem {
                    ErrorBanner(message: problem) { Task { await app.refreshFamily() } }
                }
                if let note = shown.note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                ForEach(app.family, id: \.account.login) { repo in
                    ChildDayCard(repo: repo, day: shown.date, now: now) { open($0, of: repo.account) }
                }

                UnreadCard(now: now, openItem: { show(.unread($0)) }, openList: { tab in
                    if let selected = app.repository { open(.list(tab), of: selected.account) }
                })

                let grades = NewGrade.all(in: app.family)
                if !grades.isEmpty {
                    NewGradesCard(grades: grades, childCount: app.family.count) {
                        show(.grade($0.grade, of: $0.account))
                    }
                }

                let upcoming = UpcomingEvent.list(
                    app.family.map { ($0.account, $0.events) }, shownDay: shown.date, now: now)
                if !upcoming.isEmpty {
                    UpcomingCard(events: Array(upcoming.prefix(Self.upcomingLimit)),
                                 childCount: app.family.count, now: now) { item in
                        if let account = item.accounts.first { open(.event(id: item.event.id), of: account) }
                    }
                }

                if let lastSync {
                    Text("Zsynchronizowano \(lastSync.formattedPL("d MMM, HH:mm"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.xs)
                }
            }
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle(SchoolDay.title(of: shown.date, now: now))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            DayToolbarItem(day: shown.date, isRefreshing: app.family.contains { $0.isRefreshing })
        }
        .refreshable { await app.refreshFamily() }
        // Again after midnight: the new day may need a week that isn't here yet.
        .task(id: LibrusDate.calendar.startOfDay(for: now)) { await app.refreshFamily(onlyStale: true) }
    }

    // MARK: - The family as a whole

    private var problem: String? {
        FamilyNames.merged(
            app.family.compactMap { repo in
                (repo.lastError ?? repo.syncWarning).map { (repo.account, $0) }
            },
            of: app.family.count)
    }

    /// The oldest one: the screen is only as fresh as its stalest part.
    private var lastSync: Date? {
        let dates = app.family.map(\.lastSync)
        return dates.contains(nil) ? nil : dates.compactMap { $0 }.min()
    }

    // MARK: - Navigation

    private func show(_ detail: Detail) {
        Haptics.tap()
        self.detail = detail
    }

    private func open(_ target: PulpitTarget, of account: AccountSummary) {
        Haptics.tap()
        let isInBar = layout.contains(target.tab)
        Task { await app.open(target, of: account.login, isInBar: isInBar) }
    }
}

/// Date of the day shown, in the top-right corner.
///
/// It is information, not a control, so on iOS 26 it opts out of the glass capsule
/// toolbar items get by default. `fixedSize` matters: without it the bar hands the
/// item a sliver of width and the text truncates to "piątek, 1…".
private struct DayToolbarItem: ToolbarContent {
    let day: Date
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
            Text(day.formattedPL("EEEE, d MMM"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
