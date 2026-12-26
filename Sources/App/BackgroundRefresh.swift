import Foundation
import BackgroundTasks

/// Opt-in background checks (new grades / timetable changes / new messages).
/// iOS decides if/when this actually runs and throttles sideloaded apps heavily,
/// so it's best-effort — the in-app badges are the reliable path.
enum BackgroundRefresh {
    static let taskIdentifier = "pl.plewinscy.dzienniczek.refresh"

    enum Keys {
        static let grades = "notifyNewGrades"
        static let timetable = "notifyTimetableChanges"
        static let messages = "notifyNewMessages"
    }

    /// Back-compat alias for the original single toggle.
    static let enabledKey = Keys.grades

    static var anyEnabled: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: Keys.grades) || d.bool(forKey: Keys.timetable) || d.bool(forKey: Keys.messages)
    }

    /// iOS almost never runs `BGTaskScheduler` for sideloaded apps, so the same
    /// checks also run when the app is opened / returns to the foreground. Throttled
    /// so bouncing in and out doesn't re-hit every endpoint on each switch.
    private static let lastForegroundCheckKey = "lastForegroundNotificationCheck"

    /// On the main actor, so two children refreshed together can't both find it due.
    @MainActor static func runForegroundChecksIfDue(
        session: LibrusSession, minInterval: TimeInterval = 15 * 60
    ) async {
        guard anyEnabled else { return }
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let last = d.double(forKey: lastForegroundCheckKey)
        if last > 0, now - last < minInterval { return }
        d.set(now, forKey: lastForegroundCheckKey)
        await runAllChecks(session: session)
    }

    private static var didRegister = false

    /// Call once, before the app finishes launching.
    static func register() {
        guard !didRegister else { return }
        didRegister = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refreshTask)
        }
    }

    static func scheduleIfEnabled() {
        guard anyEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        scheduleIfEnabled() // chain the next run

        let work = Task {
            await runAllChecks()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    static func runAllChecks(session: LibrusSession? = nil) async {
        // One session for all three checks — a single token refresh, not three
        // separate ones hammering the portal on every background wake-up. The
        // foreground caller passes its live session so we don't spin up a second one.
        let session = session ?? LibrusSession()
        guard await session.isLoggedIn else { return }
        // Every child gets its own pass; with several children the notification
        // says whose grade / lesson / message it is.
        let accounts = await session.accounts
        for account in accounts {
            let label = accounts.count > 1 ? account.shortName : nil
            await runGradeCheck(session: session, account: account, label: label)
            await runTimetableCheck(session: session, account: account, label: label)
            await runMessageCheck(session: session, account: account, label: label)
        }
    }

    // MARK: - Grades

    /// Fetch grades and notify about the ones neither opened nor announced yet. The
    /// "nowa" badge stays: it goes away when the user looks at the grades.
    static func runGradeCheck(session: LibrusSession, account: AccountSummary, label: String?) async {
        let seen = SeenStores(account: account.login)
        guard UserDefaults.standard.bool(forKey: Keys.grades), seen.grades.hasBaseline else { return }
        let api = LibrusAPI(session: session, account: account.login)

        guard let rawGrades = await api.grades().value else { return }
        let newIDs = seen.gradesToNotify(in: Set(rawGrades.map(\.id)))
        guard !newIDs.isEmpty else { return }

        var subjects = Lookups.load(account: account.login)?.subjects ?? LookupTable()
        subjects.update(from: await api.subjects()) { ($0.id, $0.name) }

        let newGrades: [GradeItem] = rawGrades
            .filter { newIDs.contains($0.id) }
            .map { g in
                GradeItem(
                    id: g.id, raw: g.grade, value: GradeMath.numericValue(of: g.grade),
                    weight: 0, semester: g.semester, kind: .normal, categoryName: "",
                    teacherName: "", subjectId: g.subject?.id ?? -1,
                    subjectName: subjects[g.subject?.id] ?? "przedmiot",
                    date: nil, comment: nil
                )
            }

        await NotificationManager.notifyNewGrades(newGrades, child: account.login, student: label)
        // Logged out meanwhile? Then the stores are gone and must stay gone.
        guard seen.grades.hasBaseline else { return }
        seen.notifiedGrades.merge(newIDs)
    }

    // MARK: - Timetable changes

    /// Scan this + next week for cancellations, substitutions and room changes,
    /// notify new ones.
    static func runTimetableCheck(session: LibrusSession, account: AccountSummary, label: String?) async {
        let seen = SeenStores(account: account.login)
        guard UserDefaults.standard.bool(forKey: Keys.timetable),
              seen.timetableChanges.hasBaseline else { return }
        let api = LibrusAPI(session: session, account: account.login)

        var rooms = Lookups.load(account: account.login)?.classrooms ?? LookupTable()
        if rooms.values.isEmpty {
            rooms.update(from: await api.classrooms()) { ($0.id, $0.displayName) }
        }

        var days: [TimetableDay] = []
        for offset in [0, 7] {
            let weekStart = LibrusDate.addDays(offset, to: LibrusDate.weekStart())
            guard let raw = try? await api.timetable(weekStart: weekStart) else { continue }
            days += TimetableMapper.days(from: raw, rooms: rooms)
        }

        let changes = TimetableChange.upcoming(in: days)
        await NotificationManager.notifyTimetableChanges(
            seen.newTimetableChanges(in: changes), child: account.login, student: label)
        // Logged out meanwhile? Then the stores are gone and must stay gone.
        guard !days.isEmpty, seen.timetableChanges.hasBaseline else { return }
        seen.markTimetableChangesSeen(changes)
    }

    // MARK: - Messages

    static func runMessageCheck(session: LibrusSession, account: AccountSummary, label: String?) async {
        guard UserDefaults.standard.bool(forKey: Keys.messages) else { return }
        let seen = SeenStores(account: account.login)
        let client = MessagesClient(session: session, account: account.login)
        guard let list = try? await client.inbox() else { return }
        guard await session.isLoggedIn else { return }

        let unread = list.filter(\.isUnread)
        let newIDs = seen.messageIDs.newOnes(in: Set(unread.map(\.id)))
        guard !newIDs.isEmpty else {
            seen.messageIDs.merge(Set(list.map(\.id)))
            return
        }
        await NotificationManager.notifyNewMessages(
            unread.filter { newIDs.contains($0.id) }, child: account.login, student: label)
        seen.messageIDs.merge(Set(list.map(\.id)))
    }
}
