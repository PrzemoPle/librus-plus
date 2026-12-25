import Foundation
import Observation

/// How the last child switch was made — `RootView` slides the tabs in the
/// direction of a swipe and cross-fades for a pick from the menu.
enum ChildSwitchDirection {
    case menu, forward, backward
}

/// Top-level app state: whether we have a session, which child is shown, and one
/// repository per child (created lazily, kept alive so switching back is instant).
@MainActor
@Observable
final class AppState {
    enum Phase: Equatable {
        case loading
        case loggedOut
        case loggedIn
    }

    private(set) var phase: Phase = .loading
    let session: LibrusSession

    init(session: LibrusSession = LibrusSession()) {
        self.session = session
    }

    /// Repository of the child currently shown.
    private(set) var repository: DataRepository?
    /// Every child linked to the Konto LIBRUS, in portal order.
    private(set) var accounts: [AccountSummary] = []
    /// Konto LIBRUS e-mail, for the settings screen.
    private(set) var portalLogin: String?

    /// Survives a child switch, which rebuilds the tab view.
    var selectedTab: MainTab = .dashboard
    /// Week shown in the timetable. Lives here, not in the view, so swiping to the
    /// other child keeps the same week on screen for comparison.
    var timetableWeekStart: Date = LibrusDate.defaultTimetableWeekStart()
    /// Terminarz entry to scroll to and highlight; set by the dashboard card and
    /// consumed by `EventsView`.
    var focusedEventID: Int?
    private(set) var lastSwitch: ChildSwitchDirection = .menu

    var loginError: String?
    var isLoggingIn = false
    /// True while a child switch is in flight — the switcher disables itself.
    private(set) var isSwitchingAccount = false

    @ObservationIgnored private var repositories: [String: DataRepository] = [:]

    func bootstrap() async {
        if await session.isLoggedIn {
            await activateSelectedAccount()
            phase = .loggedIn
            await repository?.refreshAll(week: timetableWeekStart)
        } else {
            phase = .loggedOut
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
            await repository?.refreshAll(week: timetableWeekStart)
        } catch {
            loginError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func logOut() async {
        // A sync still in flight for any child must not write its data back after
        // the wipe — close them all first.
        for repo in repositories.values { repo.close() }
        // Every child's cache lives in the same directory — one wipe covers all.
        DataRepository.clearLocal()
        await session.logOut()
        repositories = [:]
        repository = nil
        accounts = []
        portalLogin = nil
        phase = .loggedOut
    }

    /// Shows another child's data. Tabs are rebuilt by `RootView` (keyed on the
    /// account), so navigation starts fresh; the selected tab is kept.
    func switchAccount(to login: String, direction: ChildSwitchDirection = .menu) async {
        guard login != repository?.account.login, !isSwitchingAccount else { return }
        isSwitchingAccount = true
        lastSwitch = direction
        do {
            try await session.select(accountLogin: login)
            await activateSelectedAccount()
            isSwitchingAccount = false
        } catch {
            isSwitchingAccount = false
            repository?.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }
        // The switch itself is done — don't hold the switcher until Librus answers.
        await repository?.refreshAllIfStale(week: timetableWeekStart)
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
        // Grades, timetable and messages load side by side and may all report the
        // same dead session — leave `.loggedIn` before the first suspension.
        phase = .loggedOut
        loginError = "Sesja Librusa wygasła lub zmieniło się hasło — zaloguj się ponownie."
        for repo in repositories.values { repo.close() }
        repositories = [:]
        repository = nil
        accounts = []
        await session.logOut()
    }

    private func activateSelectedAccount() async {
        accounts = await session.accounts
        portalLogin = await session.portalLogin
        guard let selected = await session.selectedAccount else {
            repository = nil
            return
        }
        let repo = repositories[selected.login] ?? makeRepository(for: selected)
        repositories[selected.login] = repo
        for (login, other) in repositories { other.isActive = login == selected.login }
        repo.calendarLabel = accounts.count > 1 ? selected.shortName : nil
        repo.adoptsLegacyCalendarEntries = selected.login == accounts.first?.login
        repository = repo
    }

    private func makeRepository(for account: AccountSummary) -> DataRepository {
        let repo = DataRepository(session: session, account: account)
        repo.onSessionExpired = { [weak self] in
            Task { await self?.handleSessionExpired() }
        }
        return repo
    }
}
