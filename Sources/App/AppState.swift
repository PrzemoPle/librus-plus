import Foundation
import Observation

/// How the last child switch was made — `RootView` slides the tabs in the
/// direction of a swipe and cross-fades for a pick from the menu.
enum ChildSwitchDirection {
    case menu, forward, backward
}

/// Where a tap on the Pulpit or on a notification leads, always for one particular
/// child.
enum PulpitTarget: Equatable {
    case plan(day: Date)
    case event(id: Int)
    case message(id: Int)
    case list(MainTab)

    var tab: MainTab {
        switch self {
        case .plan: return .timetable
        case .event: return .events
        case .message: return .messages
        case .list(let tab): return tab
        }
    }
}

/// Top-level app state: whether we have a session, which child is selected, and one
/// repository per child, all kept fresh because the Pulpit shows them side by side.
@MainActor
@Observable
final class AppState {
    enum Phase: Equatable {
        case loading
        case loggedOut
        case loggedIn
    }

    private(set) var phase: Phase = .loading
    /// Another one while the preview is open, so real and made-up data never meet.
    private(set) var session: LibrusSession
    /// The app shows made-up children (`Demo`).
    private(set) var isDemo = false

    init(session: LibrusSession = LibrusSession()) {
        self.session = session
    }

    /// Repository of the selected child: the one every screen but the Pulpit shows.
    private(set) var repository: DataRepository?
    /// All children, in portal order.
    private(set) var family: [DataRepository] = []
    /// Every child linked to the Konto LIBRUS, in portal order.
    private(set) var accounts: [AccountSummary] = []
    /// Konto LIBRUS e-mail, for the settings screen.
    private(set) var portalLogin: String?

    /// Survives a child switch, which rebuilds the tab view.
    var selectedTab: MainTab = .dashboard
    /// Week shown in the timetable. Lives here, not in the view, so swiping to the
    /// other child keeps the same week on screen for comparison.
    var timetableWeekStart: Date = LibrusDate.defaultTimetableWeekStart()
    /// Terminarz entry to scroll to and highlight; set by the Pulpit and consumed by
    /// `EventsView`.
    var focusedEventID: Int?
    /// Day to scroll to in Plan; set by the Pulpit and consumed by `TimetableView`.
    var focusedDay: Date?
    /// Message to open in Wiadomości; set by a tapped notification and consumed by
    /// `MessagesView`, as soon as the message is on the list.
    var focusedMessageID: Int?
    /// Goes up when a notification is tapped: `RootView` then rebuilds the tabs, so a
    /// message or a form left open doesn't cover the screen that was asked for.
    private(set) var navigationEpoch = 0
    /// Screen opened on top of the Pulpit when it has no tab of its own. Lives here
    /// because opening the other child's screen rebuilds the tabs.
    var openedFromPulpit: MainTab?
    private(set) var lastSwitch: ChildSwitchDirection = .menu

    var loginError: String?
    var isLoggingIn = false
    /// True while a child switch is in flight — the switcher disables itself.
    private(set) var isSwitchingAccount = false

    func bootstrap() async {
        if await session.isLoggedIn {
            await activateSelectedAccount()
            phase = .loggedIn
            await refreshFamily()
        } else {
            phase = .loggedOut
        }
    }

    /// Every child side by side: the selected one with the week open in Plan, the
    /// others with the current week. `onlyStale` skips what was fetched a moment ago.
    func refreshFamily(onlyStale: Bool = false) async {
        let selectedWeek = timetableWeekStart
        await withTaskGroup(of: Void.self) { group in
            for repo in family {
                let week = repo.isActive ? selectedWeek : LibrusDate.weekStart()
                group.addTask {
                    if onlyStale {
                        await repo.refreshAllIfStale(week: week)
                    } else {
                        await repo.refreshAll(week: week)
                    }
                }
            }
        }
    }

    func logIn(login: String, password: String) async {
        isLoggingIn = true
        loginError = nil
        defer { isLoggingIn = false }
        do {
            try await session.logIn(
                login: login.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            await activateSelectedAccount()
            phase = .loggedIn
            await refreshFamily()
        } catch {
            loginError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Preview

    /// The whole app on made-up data, for a parent who hasn't logged in yet.
    func openDemo() async {
        guard phase == .loggedOut, !isDemo, !isLoggingIn else { return }
        isDemo = true
        loginError = nil
        session = Demo.start()
        await activateSelectedAccount()
        phase = .loggedIn
        await refreshFamily()
    }

    func closeDemo() {
        guard isDemo else { return }
        phase = .loggedOut
        for repo in family { repo.close() }
        forgetFamily()
        portalLogin = nil
        selectedTab = .dashboard
        timetableWeekStart = LibrusDate.defaultTimetableWeekStart()
        Demo.stop()
        // Only now: a session belongs for good to the side it was made on.
        session = LibrusSession(credentials: nil)
        isDemo = false
    }

    // MARK: - Logging out

    func logOut() async {
        if isDemo { return closeDemo() }
        // A sync still in flight for any child must not write its data back after
        // the wipe — close them all first.
        for repo in family { repo.close() }
        // Every child's cache lives in the same directory — one wipe covers all.
        DataRepository.clearLocal()
        await session.logOut()
        forgetFamily()
        portalLogin = nil
        phase = .loggedOut
    }

    /// Shows another child's data. Tabs are rebuilt by `RootView` (keyed on the
    /// account), so navigation starts fresh; the selected tab is kept.
    func switchAccount(to login: String, direction: ChildSwitchDirection = .menu) async {
        guard login != repository?.account.login, await select(login, direction: direction) else { return }
        // The switch itself is done — don't hold the switcher until Librus answers.
        await repository?.refreshAllIfStale(week: timetableWeekStart)
    }

    /// Opens a screen of one child from the Pulpit, selecting that child first. The
    /// screen gets its own tab when it has one (`isInBar`), otherwise it is pushed.
    func open(_ target: PulpitTarget, of login: String, isInBar: Bool) async {
        guard await select(login, direction: .menu) else { return }
        // Only now: the previous child's screens would swallow the hints.
        switch target {
        case .plan(let day):
            timetableWeekStart = LibrusDate.weekStart(of: day)
            focusedDay = day
        case .event(let id):
            focusedEventID = id
        case .message(let id):
            focusedMessageID = id
        case .list:
            break
        }
        if isInBar { selectedTab = target.tab } else { openedFromPulpit = target.tab }
        if case .message(let id) = target { await fetchFocusedMessage(id) }
        await repository?.refreshAllIfStale(week: timetableWeekStart)
    }

    /// Opens what a tapped notification is about.
    func open(_ route: NotificationRoute, isInBar: Bool) async {
        // The child may have been unlinked, or another parent has logged in since.
        guard accounts.contains(where: { $0.login == route.child }) else { return }
        lastSwitch = .menu
        navigationEpoch += 1
        openedFromPulpit = nil
        if !isInBar { selectedTab = .dashboard }
        await open(route.target, of: route.child, isInBar: isInBar)
    }

    /// The inbox on the phone may be older than the notification. Asked for twice at
    /// most: a load already under way may have started before the message came.
    private func fetchFocusedMessage(_ id: Int) async {
        guard let repo = repository else { return }
        for _ in 1...2 where !repo.hasInInbox(id) { await repo.loadMessages() }
        if !repo.hasInInbox(id), focusedMessageID == id { focusedMessageID = nil }
    }

    /// True when `login` is the selected child afterwards.
    private func select(_ login: String, direction: ChildSwitchDirection) async -> Bool {
        if login == repository?.account.login { return true }
        guard !isSwitchingAccount else { return false }
        isSwitchingAccount = true
        defer { isSwitchingAccount = false }
        lastSwitch = direction
        do {
            try await session.select(accountLogin: login)
            await activateSelectedAccount()
            return repository?.account.login == login
        } catch {
            repository?.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    /// Reading a message or an announcement settles it for every child who got it.
    func markRead(_ item: UnreadItem) {
        for copy in item.copies { repository(of: copy.account)?.markRead(copy.content) }
    }

    func repository(of account: AccountSummary) -> DataRepository? {
        family.first { $0.account.login == account.login }
    }

    /// Next (or previous) child in portal order, wrapping around. No-op with one child.
    func switchToAdjacentAccount(forward: Bool) async {
        guard let next = Self.adjacentLogin(
            in: accounts, current: repository?.account.login, forward: forward
        ) else { return }
        await switchAccount(to: next, direction: forward ? .forward : .backward)
    }

    nonisolated static func adjacentLogin(
        in accounts: [AccountSummary], current: String?, forward: Bool
    ) -> String? {
        guard accounts.count > 1, let current,
              let index = accounts.firstIndex(where: { $0.login == current }) else { return nil }
        let count = accounts.count
        return accounts[(index + (forward ? 1 : count - 1)) % count].login
    }

    /// A week left behind in the past (the app sat in the background over the
    /// weekend) snaps back to the default; a week the user paged ahead to stays.
    func normalizeTimetableWeek() {
        if timetableWeekStart < LibrusDate.weekStart() {
            timetableWeekStart = LibrusDate.defaultTimetableWeekStart()
        }
    }

    /// Called when a data request finds the session is truly dead (refresh + re-auth failed).
    /// Keeps the cached data so the user isn't staring at a blank screen after re-login.
    func handleSessionExpired() async {
        guard phase == .loggedIn else { return }
        if isDemo { return closeDemo() }
        // Grades, timetable and messages load side by side and may all report the
        // same dead session — leave `.loggedIn` before the first suspension.
        phase = .loggedOut
        loginError = "Sesja Librusa wygasła lub zmieniło się hasło — zaloguj się ponownie."
        for repo in family { repo.close() }
        forgetFamily()
        await session.logOut()
    }

    private func forgetFamily() {
        repository = nil
        family = []
        accounts = []
        focusedEventID = nil
        focusedDay = nil
        focusedMessageID = nil
        openedFromPulpit = nil
    }

    private func activateSelectedAccount() async {
        let session = session
        let linked = await session.accounts
        let selected = await session.selectedAccount?.login
        let login = await session.portalLogin
        // The preview may have been closed in the meantime.
        guard session === self.session else { return }
        portalLogin = login
        accounts = linked

        let children = linked.map { account in repository(of: account) ?? makeRepository(for: account) }
        for repo in family where !children.contains(where: { $0 === repo }) { repo.close() }
        for (index, repo) in children.enumerated() {
            repo.calendarLabel = children.count > 1 ? repo.account.shortName : nil
            repo.adoptsLegacyCalendarEntries = index == 0
            repo.isActive = repo.account.login == selected
        }
        family = children
        repository = children.first { $0.isActive }

        guard !isDemo else { return }
        SharedStore.update { $0.link(linked.map { ($0.login, $0.shortName) }, selected: selected) }
        for repo in children { repo.publishToWidget() }
        WidgetRefresher.reload()
    }

    private func makeRepository(for account: AccountSummary) -> DataRepository {
        let repo = DataRepository(session: session, account: account)
        // One child's broken link is that child's problem, shown on the Pulpit. When
        // the whole session is dead, the selected child's requests report it too.
        repo.onSessionExpired = { [weak self, weak repo] in
            guard let repo, repo.isActive else { return }
            Task { await self?.handleSessionExpired() }
        }
        return repo
    }
}
