import Foundation
import Observation

/// Parts of the core data that refresh independently of each other.
enum SyncSection: CaseIterable {
    case grades, attendance, announcements, events, notes, school

    var label: String {
        switch self {
        case .grades: return "oceny"
        case .attendance: return "frekwencja"
        case .announcements: return "ogłoszenia"
        case .events: return "terminarz"
        case .notes: return "uwagi"
        case .school: return "dane szkoły"
        }
    }
}

/// Why a list on screen is empty. Only `.known` allows a "Brak ocen".
enum EmptyReason: Equatable {
    case checking
    case failed
    case known
}

/// The single source of truth for all screens. Fetches every endpoint, joins by
/// id, caches results, exposes display-ready models.
@MainActor
@Observable
final class DataRepository {
    let session: LibrusSession
    /// The child this repository holds data for.
    let account: AccountSummary
    private let api: LibrusAPI
    private let messages: MessagesClient
    private let seen: SeenStores
    @ObservationIgnored private let flights = SingleFlight()
    /// Logged out: a request still on its way must not bring the data back.
    @ObservationIgnored private var isClosed = false

    /// True for the selected child — only that one feeds the widget. Every child is
    /// kept fresh, so a switch may not bring a new download; publish what is here.
    @ObservationIgnored var isActive = false {
        didSet { if isActive, !oldValue, !timetableWeeks.isEmpty { publishToWidget() } }
    }
    /// Prefix for calendar entries when more than one child is linked.
    @ObservationIgnored var calendarLabel: String?
    /// True for the child that older builds showed (first in portal order): only
    /// its sync may take over calendar entries planted before entries were tagged.
    @ObservationIgnored var adoptsLegacyCalendarEntries = false

    // Published state -------------------------------------------------------
    var studentName: String = ""
    var schoolYear = SchoolYearInfo()

    var subjectGrades: [SubjectGrades] = []
    var attendanceSummary = AttendanceSummary()
    var attendanceItems: [AttendanceItem] = []
    var announcements: [AnnouncementItem] = []
    var events: [CalendarEvent] = []
    var notes: [NoteItem] = []
    var messagesInbox: [MessageItem] = []
    var messagesSent: [MessageItem] = []
    var bellSchedule: [BellPeriod] = []
    var schoolName: String?

    var currentSemester: Int { schoolYear.semester() }

    /// week-start (yyyy-MM-dd) -> day list
    var timetableWeeks: [String: [TimetableDay]] = [:]

    /// Last sync that brought back everything.
    var lastSync: Date?
    var isRefreshing = false
    var lastError: String?
    /// What the last sync could not refresh; empty after a complete one.
    private(set) var staleSections: [SyncSection] = []

    /// Weeks with a request in flight, their last failure and last success — keyed
    /// like `timetableWeeks`.
    private(set) var loadingWeeks: Set<String> = []
    private(set) var timetableErrors: [String: String] = [:]
    private(set) var timetableSyncedAt: [String: Date] = [:]

    var messagesError: String?
    /// The "Wysłane" folder failed on its own; the inbox may still be fine.
    private(set) var sentMessagesFailed = false
    /// Last successful inbox scrape; nil until the first one in this run.
    private(set) var messagesLastSync: Date?
    /// Further pages of a folder, fetched on demand.
    private(set) var olderMessages: [MessagesClient.Folder: OlderMessages] = [:]
    private(set) var foldersLoadingOlder: Set<MessagesClient.Folder> = []
    private(set) var olderMessagesErrors: [MessagesClient.Folder: String] = [:]
    /// Messages started and not sent, by `MessageDraft.Key.name`.
    private var drafts: [String: MessageDraft] = [:]
    @ObservationIgnored private var openedMessages: OpenedMessages

    /// Set by `AppState`; invoked when a request proves the session is dead.
    @ObservationIgnored var onSessionExpired: (@MainActor () -> Void)?

    /// Dictionaries the raw data is joined with, remembered between launches.
    @ObservationIgnored private var lookups: Lookups
    /// Last core sync that got an answer, complete or not — gates `refreshCoreIfStale`.
    @ObservationIgnored private var coreCheckedAt: Date?

    /// Locally-tracked "read" state (Librus has no student-side write for these).
    private var readAnnouncementIDs: Set<String> = []
    private var readMessageIDs: Set<Int> = []

    /// Bumped after every grade sync so the `seen.grades`-backed views recompute.
    private var gradeSeenTick = 0

    /// Grades that appeared since the user last opened the Oceny tab. Empty on first sync.
    var unseenGradeCount: Int {
        _ = gradeSeenTick
        return seen.grades.newOnes(in: allGradeIDs).count
    }

    /// The same grades, newest first.
    var unseenGrades: [GradeItem] {
        _ = gradeSeenTick
        let new = seen.grades.newOnes(in: allGradeIDs)
        guard !new.isEmpty else { return [] }
        return subjectGrades.flatMap(\.grades)
            .filter { new.contains($0.id) }
            .sorted { ($0.date ?? .distantPast, $0.id) > ($1.date ?? .distantPast, $1.id) }
    }

    func isGradeUnseen(_ grade: GradeItem) -> Bool {
        _ = gradeSeenTick
        return seen.grades.newOnes(in: allGradeIDs).contains(grade.id)
    }

    func markGradesSeen() {
        seen.grades.merge(allGradeIDs)
        gradeSeenTick &+= 1
    }

    /// Opened from the Pulpit: the other new grades are still waiting.
    func markGradeSeen(_ grade: GradeItem) {
        seen.grades.merge([grade.id])
        gradeSeenTick &+= 1
    }

    private var allGradeIDs: Set<Int> {
        Set(subjectGrades.flatMap { $0.grades.map(\.id) })
    }

    init(session: LibrusSession, account: AccountSummary) {
        self.session = session
        self.account = account
        self.api = LibrusAPI(session: session, account: account.login)
        self.messages = MessagesClient(session: session, account: account.login)
        self.seen = SeenStores(account: account.login)
        self.lookups = Lookups.load(account: account.login) ?? Lookups()
        self.openedMessages = OpenedMessages.load(account: account.login)
        self.studentName = account.studentName ?? ""
        self.drafts = Cache.load([String: MessageDraft].self, from: draftsCacheName) ?? [:]
        loadCache()
    }

    // Every child has its own cache files; the "seen" sets are scoped the same way.
    private var snapshotCacheName: String { "snapshot_\(Cache.safeName(account.login))" }
    private var timetableCacheName: String { "timetable_\(Cache.safeName(account.login))" }
    private var draftsCacheName: String { "drafts_\(Cache.safeName(account.login))" }

    // MARK: - Cache

    private struct Snapshot: Codable {
        var studentName: String
        var schoolYear: SchoolYearInfo
        var subjectGrades: [SubjectGrades]
        var attendanceSummary: AttendanceSummary
        var attendanceItems: [AttendanceItem]
        var announcements: [AnnouncementItem]
        var events: [CalendarEvent]?
        var notes: [NoteItem]
        var messagesInbox: [MessageItem]
        var messagesSent: [MessageItem]?
        var bellSchedule: [BellPeriod]?
        var schoolName: String?
        var lastSync: Date?
        var readAnnouncementIDs: [String]
        var readMessageIDs: [Int]?
        /// Written by builds before 1.3.3; now part of `Lookups`.
        var classroomNames: [Int: String]?
        var timetableSyncedAt: [String: Date]?
    }

    private func loadCache() {
        guard let s = Cache.load(Snapshot.self, from: snapshotCacheName) else { return }
        studentName = s.studentName
        schoolYear = s.schoolYear
        subjectGrades = s.subjectGrades
        attendanceSummary = s.attendanceSummary
        attendanceItems = s.attendanceItems
        announcements = s.announcements
        events = s.events ?? []
        notes = s.notes
        messagesInbox = s.messagesInbox
        messagesSent = s.messagesSent ?? []
        bellSchedule = s.bellSchedule ?? []
        schoolName = s.schoolName
        lastSync = s.lastSync
        readAnnouncementIDs = Set(s.readAnnouncementIDs)
        readMessageIDs = Set(s.readMessageIDs ?? [])
        if lookups.classrooms.values.isEmpty, let rooms = s.classroomNames {
            lookups.classrooms = LookupTable(rooms)
        }
        timetableSyncedAt = s.timetableSyncedAt ?? [:]
        if let cachedWeeks = Cache.load([String: [TimetableDay]].self, from: timetableCacheName) {
            timetableWeeks = cachedWeeks
        }
    }

    private func saveCache() {
        guard !isClosed else { return }
        let snap = Snapshot(
            studentName: studentName, schoolYear: schoolYear,
            subjectGrades: subjectGrades, attendanceSummary: attendanceSummary,
            attendanceItems: attendanceItems, announcements: announcements,
            events: events, notes: notes, messagesInbox: messagesInbox,
            messagesSent: messagesSent,
            bellSchedule: bellSchedule, schoolName: schoolName,
            lastSync: lastSync, readAnnouncementIDs: Array(readAnnouncementIDs),
            readMessageIDs: Array(readMessageIDs),
            timetableSyncedAt: timetableSyncedAt
        )
        Cache.save(snap, as: snapshotCacheName)
        Cache.save(timetableWeeks, as: timetableCacheName)
    }

    /// Stops this repository for good: running requests are cancelled and whatever
    /// still comes back is dropped instead of being written to the phone.
    func close() {
        isClosed = true
        onSessionExpired = nil
        flights.cancelAll()
    }

    /// Wipes everything the app keeps on the phone, for every child.
    static func clearLocal() {
        Cache.clearAll()
        AttachmentFiles.clearAll()
        SharedStore.clear()
        WidgetRefresher.reload()
    }

    // MARK: - Notification "seen" tracking

    func markTimetableChangesSeen() {
        guard !isClosed, !timetableWeeks.isEmpty else { return }
        seen.markTimetableChangesSeen(upcomingChanges)
    }

    private var upcomingChanges: [TimetableChange] {
        TimetableChange.upcoming(in: timetableWeeks.values.flatMap { $0 })
    }

    func markMessagesSeen() {
        guard !isClosed, messagesLastSync != nil || !messagesInbox.isEmpty else { return }
        seen.messageIDs.merge(Set(messagesInbox.map(\.id)))
    }

    // MARK: - Refreshing everything

    /// Everything a parent looks at, fetched side by side: grades and the rest of
    /// the core data, the plan for this week and for `week` (the one open in Plan),
    /// the inbox.
    func refreshAll(week: Date) async {
        async let core: Void = refreshCore()
        async let plan: Void = loadTimetables(including: week, maxAge: 0)
        async let inbox: Void = loadMessages()
        _ = await (core, plan, inbox)
    }

    /// Same, but only what is older than a moment. For launches of a screen, child
    /// switches and returns to the app, so tapping around doesn't re-hit everything.
    func refreshAllIfStale(week: Date) async {
        async let core: Void = refreshCoreIfStale()
        async let plan: Void = loadTimetables(including: week)
        async let inbox: Void = loadMessagesIfStale()
        _ = await (core, plan, inbox)
    }

    // MARK: - Core refresh

    func refreshCore() async {
        await flights.run("core") { [self] in
            isRefreshing = true
            defer { isRefreshing = false }
            do {
                try await withOneRetry { try await self.performCoreFetch() }
                guard !isClosed else { return }
                lastError = nil
                // Sideload can't rely on the background task firing — also surface new
                // grades / timetable changes / messages as notifications on open.
                await BackgroundRefresh.runForegroundChecksIfDue(session: session)
                guard !isClosed else { return }
                await syncCalendarIfEnabled()
            } catch {
                lastError = report(error)
            }
        }
    }

    /// Mirror the freshly-fetched Terminarz into the system Calendar. Idempotent —
    /// an unchanged entry is not re-saved, so running it after every refresh is cheap.
    @discardableResult
    func syncCalendarIfEnabled() async -> CalendarSync.SyncResult? {
        guard CalendarSync.isEnabled else { return nil }
        return await CalendarSync.sync(events: events, bellSchedule: bellSchedule,
                                       account: account.login, label: calendarLabel,
                                       adoptsLegacy: adoptsLegacyCalendarEntries)
    }

    /// Refresh only when the last sync is older than `maxAge`.
    func refreshCoreIfStale(maxAge: TimeInterval = 90) async {
        if let last = coreCheckedAt ?? lastSync, Date().timeIntervalSince(last) < maxAge { return }
        await refreshCore()
    }

    /// A sync that went through except for a few parts says which — silence would
    /// pass yesterday's grades off as today's.
    var syncWarning: String? {
        staleSections.isEmpty ? nil : Self.warning(for: staleSections)
    }

    /// The reason to show on the screen of one section, if there is one.
    func problem(with section: SyncSection) -> String? {
        lastError ?? (staleSections.contains(section) ? Self.warning(for: [section]) : nil)
    }

    private static func warning(for sections: [SyncSection]) -> String {
        "Nie udało się odświeżyć: \(sections.map(\.label).joined(separator: ", ")). "
            + "Widoczne dane mogą być nieaktualne."
    }

    func emptyReason(for section: SyncSection) -> EmptyReason {
        if problem(with: section) != nil { return .failed }
        return coreCheckedAt == nil && lastSync == nil ? .checking : .known
    }

    /// One automatic retry after a short pause for transient failures. Auth-dead
    /// errors are not retried — they need a re-login, not another attempt.
    private func withOneRetry(_ op: () async throws -> Void) async throws {
        do { try await op() }
        catch {
            guard Self.isRetryable(error) else { throw error }
            try? await Task.sleep(for: .seconds(2))
            try await op()
        }
    }

    private static func isRetryable(_ error: Error) -> Bool {
        guard let api = error as? APIError else { return true }
        switch api {
        case .tokenExpired, .invalidCredentials, .captchaNeeded: return false
        default: return true
        }
    }

    private func performCoreFetch() async throws {
        // Dictionaries + primary data, fetched concurrently.
        let api = self.api
        async let meT = api.me()
        async let subjectsT = api.subjects()
        async let usersT = api.users()
        async let categoriesT = api.gradeCategories()
        async let commentsT = api.gradeComments()
        async let gradesT = api.grades()
        async let lessonsT = api.lessons()
        async let attTypesT = api.attendanceTypes()
        async let attsT = api.attendances()
        async let announcementsT = api.announcements()
        async let classesT = api.classes()
        async let notesT = api.notes()
        async let noteCategoriesT = api.noteCategories()
        async let eventsT = api.events()
        async let eventCategoriesT = api.eventCategories()
        async let schoolT = api.school()
        async let classroomsT = api.classrooms()

        let me = try await meT

        // Refresh the dictionaries; each keeps what it knew when its request failed.
        var names = lookups
        names.subjects.update(from: await subjectsT) { ($0.id, $0.name) }
        names.users.update(from: await usersT) { ($0.id, $0.displayName) }
        names.gradeCategories.update(from: await categoriesT) {
            ($0.id, .init(name: $0.name, weight: $0.effectiveWeight))
        }
        names.gradeComments.update(from: await commentsT) { ($0.id, $0.text) }
        names.lessonSubjects.update(from: await lessonsT) { ($0.id, $0.subject?.id ?? -1) }
        names.attendanceTypes.update(from: await attTypesT) {
            ($0.id, .init(name: $0.name, short: $0.short, colorHex: $0.colorRGB, kind: $0.kind))
        }
        names.noteCategories.update(from: await noteCategoriesT) { ($0.id, $0.name) }
        names.eventCategories.update(from: await eventCategoriesT) { ($0.id, $0.name) }
        names.classrooms.update(from: await classroomsT) { ($0.id, $0.displayName) }

        let grades = await gradesT, attendances = await attsT, notices = await announcementsT
        let studentClass = await classesT, school = await schoolT
        let remarks = await notesT, calendar = await eventsT

        // Everything is in — from here on it is one uninterrupted update.
        guard !isClosed else { return }
        let gainedClassrooms = lookups.classrooms.values.isEmpty && !names.classrooms.values.isEmpty
        lookups = names
        studentName = me.displayName

        var stale: [SyncSection] = []
        if !apply(grades: grades) { stale.append(.grades) }
        if !apply(attendances: attendances) { stale.append(.attendance) }
        if !apply(announcements: notices) { stale.append(.announcements) }
        if !apply(events: calendar) { stale.append(.events) }
        if !apply(notes: remarks) { stale.append(.notes) }
        if !apply(studentClass: studentClass, school: school) { stale.append(.school) }

        staleSections = stale
        coreCheckedAt = Date()
        if stale.isEmpty { lastSync = coreCheckedAt }
        lookups.save(account: account.login)
        saveCache()

        // First sync that learned the classroom names: re-pull the loaded weeks so
        // room numbers show up without waiting for the next manual refresh.
        if gainedClassrooms {
            for key in timetableWeeks.keys.sorted() {
                guard let week = LibrusDate.fromYMD(key), week >= LibrusDate.weekStart() else { continue }
                await loadTimetable(weekStart: week)
            }
        }
    }

    // Each `apply` returns false when the section on screen is not up to date: its
    // request failed, or a dictionary it can't be read without did.

    private func apply(grades fetched: Fetched<[RawGrade]>) -> Bool {
        guard let grades = fetched.value else { return !fetched.hasFailed }
        guard lookups.subjects.canResolve(grades.map { $0.subject?.id }),
              lookups.gradeCategories.canResolve(grades.map { $0.category?.id }) else { return false }
        subjectGrades = Self.joinGrades(grades, names: lookups)
        if !seen.grades.hasBaseline {
            seen.grades.establishBaseline(allGradeIDs)
        }
        gradeSeenTick &+= 1
        return true
    }

    private func apply(attendances fetched: Fetched<[RawAttendance]>) -> Bool {
        guard let attendances = fetched.value else { return !fetched.hasFailed }
        guard lookups.attendanceTypes.canResolve(attendances.map { $0.type?.id }) else { return false }
        (attendanceSummary, attendanceItems) = Self.joinAttendance(attendances, names: lookups)
        return true
    }

    private func apply(announcements fetched: Fetched<[RawAnnouncement]>) -> Bool {
        guard let list = fetched.value else { return !fetched.hasFailed }
        announcements = list.map { a in
            AnnouncementItem(
                id: a.id, subject: a.subject, content: a.content,
                author: lookups.users[a.addedBy?.id],
                date: LibrusDate.fromISO(a.creationDate) ?? LibrusDate.fromYMD(a.startDate),
                wasReadOnServer: a.wasRead
            )
        }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return true
    }

    private func apply(events fetched: Fetched<[RawEvent]>) -> Bool {
        guard let list = fetched.value else { return !fetched.hasFailed }
        events = list.map { e in
            CalendarEvent(
                id: e.id, date: LibrusDate.fromYMD(e.date), content: e.content,
                category: lookups.eventCategories[e.category?.id],
                subject: lookups.subjects[e.subject?.id],
                teacher: lookups.users[e.createdBy?.id],
                lessonNo: e.lessonNo,
                // Midnight is a blank hour, not a time anyone meets at.
                time: e.timeFrom.flatMap { LibrusDate.minutesOfDay($0) == 0 ? nil : $0 }
            )
        }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        return true
    }

    private func apply(notes fetched: Fetched<[RawNote]>) -> Bool {
        guard let list = fetched.value else { return !fetched.hasFailed }
        notes = list.map { n in
            NoteItem(
                id: n.id, text: n.text,
                category: lookups.noteCategories[n.category?.id],
                teacher: lookups.users[n.teacher?.id],
                date: LibrusDate.fromYMD(n.date),
                kind: n.positive == 1 ? .positive : (n.positive == 0 ? .negative : .neutral)
            )
        }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return true
    }

    private func apply(studentClass: Fetched<RawStudentClass>, school: Fetched<RawSchool>) -> Bool {
        if let sc = studentClass.value {
            schoolYear = SchoolYearInfo(
                className: sc.name.isEmpty ? nil : sc.name,
                tutor: lookups.users[sc.classTutor?.id],
                yearStart: LibrusDate.fromYMD(sc.beginSchoolYear),
                secondSemesterStart: LibrusDate.fromYMD(sc.endFirstSemester),
                yearEnd: LibrusDate.fromYMD(sc.endSchoolYear)
            )
        }
        if let school = school.value {
            schoolName = [school.name, school.town?.capitalized].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: ", ")
            bellSchedule = school.lessonsRange.enumerated().compactMap { index, r in
                guard let from = r.from, let to = r.to else { return nil }
                return BellPeriod(number: index, start: from, end: to)
            }
        }
        return !studentClass.hasFailed && !school.hasFailed
    }

    /// The text to show for `error`; a dead session is also handed to `AppState`.
    func report(_ error: Error) -> String {
        // A silent re-login that comes back with `.invalidCredentials` means the
        // stored password no longer works (user changed it) — the session is just
        // as dead as an expired token, and retrying it on every refresh risks a
        // Librus account lockout. Both cases: hand off to a clean re-login.
        switch error as? APIError {
        case .tokenExpired?, .invalidCredentials?: onSessionExpired?()
        default: break
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    // MARK: - Timetable

    /// What the Pulpit may say about this child's lessons on `date`.
    func dayPlan(on date: Date) -> DayPlan {
        let key = LibrusDate.ymdString(LibrusDate.weekStart(of: date))
        if let week = timetableWeeks[key] {
            return .known(week.first { LibrusDate.isSameDay($0.date, date) }?.entries ?? [])
        }
        if let error = timetableErrors[key], !loadingWeeks.contains(key) { return .unavailable(error) }
        return .checking
    }

    /// Set when the week on screen is a remembered one that could not be refreshed.
    func timetableWarning(weekStart: Date) -> String? {
        let key = LibrusDate.ymdString(weekStart)
        guard timetableErrors[key] != nil, timetableWeeks[key] != nil else { return nil }
        guard let synced = timetableSyncedAt[key] else { return "Nie udało się odświeżyć planu." }
        return "Nie udało się odświeżyć planu. Stan z \(synced.formattedPL("d MMM, HH:mm"))."
    }

    /// This week, the one shown in Plan, and as many weeks as it takes to reach the
    /// next day with lessons: on a Friday the phone already has to know Monday.
    private func loadTimetables(including week: Date, maxAge: TimeInterval = 90) async {
        let current = LibrusDate.weekStart()
        async let first: Void = loadTimetableIfStale(weekStart: current, maxAge: maxAge)
        if !LibrusDate.isSameDay(week, current) {
            await loadTimetableIfStale(weekStart: week, maxAge: maxAge)
        }
        await first

        let today = LibrusDate.today
        for ahead in 0..<SchoolDay.weeksSearched {
            let start = LibrusDate.addDays(7 * ahead, to: current)
            // The two fetched above don't need a second request.
            if ahead > 0, !LibrusDate.isSameDay(start, week) {
                await loadTimetableIfStale(weekStart: start, maxAge: maxAge)
            }
            guard let days = timetableWeeks[LibrusDate.ymdString(start)] else { return }
            if days.contains(where: { $0.date > today && !$0.entries.isEmpty }) { return }
        }
    }

    func loadTimetableIfStale(weekStart: Date, maxAge: TimeInterval = 90) async {
        let key = LibrusDate.ymdString(weekStart)
        if timetableWeeks[key] != nil, let last = timetableSyncedAt[key],
           Date().timeIntervalSince(last) < maxAge { return }
        await loadTimetable(weekStart: weekStart)
    }

    func loadTimetable(weekStart: Date) async {
        let key = LibrusDate.ymdString(weekStart)
        await flights.run("timetable \(key)") { [self] in
            loadingWeeks.insert(key)
            defer { loadingWeeks.remove(key) }
            do {
                try await withOneRetry { try await self.fetchTimetable(weekStart: weekStart, key: key) }
                timetableErrors[key] = nil
            } catch {
                // Kept per week, out of the app-wide error banner.
                timetableErrors[key] = report(error)
            }
        }
    }

    private func fetchTimetable(weekStart: Date, key: String) async throws {
        let raw = try await api.timetable(weekStart: weekStart)
        guard !isClosed else { return }
        timetableWeeks[key] = TimetableMapper.days(from: raw, rooms: lookups.classrooms)
        timetableSyncedAt[key] = Date()
        if !seen.timetableChanges.hasBaseline {
            seen.markTimetableChangesSeen(upcomingChanges)
        }
        saveCache()
        if isActive { publishToWidget() }
    }

    // MARK: - Messages

    func loadMessages() async {
        await flights.run("messages") { [self] in
            messagesError = nil
            do {
                try await withOneRetry { try await self.fetchInbox() }
                guard !isClosed else { return }
                messagesLastSync = Date()
            } catch {
                messagesError = report(error)
            }
            await loadSentMessages()
        }
    }

    /// Sent messages are a bonus — never let them break the inbox.
    private func loadSentMessages() async {
        let sent = try? await messages.messages(in: .sent)
        guard !isClosed else { return }
        sentMessagesFailed = sent == nil
        guard let sent else { return }
        messagesSent = newestPage(sent, of: .sent, replacing: messagesSent)
        saveCache()
    }

    func hasInInbox(_ id: Int) -> Bool { messagesInbox.contains { $0.id == id } }

    /// A folder as far as it has been loaded, newest first.
    func messages(in folder: MessagesClient.Folder) -> [MessageItem] {
        (folder == .received ? messagesInbox : messagesSent) + (olderMessages[folder]?.items ?? [])
    }

    func loadOlderMessages(in folder: MessagesClient.Folder) async {
        guard olderMessages[folder]?.hasMore == true, foldersLoadingOlder.insert(folder).inserted else { return }
        defer { foldersLoadingOlder.remove(folder) }
        olderMessagesErrors[folder] = nil
        do {
            let page = olderMessages[folder]?.nextPage ?? 1
            let list = try await messages.messages(in: folder, page: page)
            // A refresh in the meantime may have started the count over.
            guard !isClosed, olderMessages[folder]?.nextPage == page else { return }
            olderMessages[folder]?.append(
                list.items.sorted(by: MessageItem.newestFirst), pageCount: list.pageCount,
                newest: folder == .received ? messagesInbox : messagesSent)
        } catch {
            olderMessagesErrors[folder] = report(error)
        }
    }

    private func newestPage(_ list: MessagesClient.MessageList, of folder: MessagesClient.Folder,
                            replacing old: [MessageItem]) -> [MessageItem] {
        let new = list.items.sorted(by: MessageItem.newestFirst)
        olderMessages[folder, default: OlderMessages()]
            .newestPageChanged(from: old, to: new, pageCount: list.pageCount)
        return new
    }

    /// Why a message folder is empty.
    func emptyReason(for folder: MessagesClient.Folder) -> EmptyReason {
        if messagesError != nil { return .failed }
        if messagesLastSync == nil { return .checking }
        return folder == .sent && sentMessagesFailed ? .failed : .known
    }

    /// Reload the inbox only if the last successful scrape is older than `maxAge`.
    func loadMessagesIfStale(maxAge: TimeInterval = 120) async {
        if let last = messagesLastSync, Date().timeIntervalSince(last) < maxAge { return }
        await loadMessages()
    }

    private func fetchInbox() async throws {
        let list = try await messages.messages(in: .received)
        guard !isClosed else { return }
        messagesInbox = newestPage(list, of: .received, replacing: messagesInbox)
        if !seen.messageIDs.hasBaseline {
            seen.messageIDs.establishBaseline(Set(list.items.map(\.id)))
        }
        saveCache()
    }

    /// The text of a message opened before, from the phone.
    func openedContent(of message: MessageItem, in folder: MessagesClient.Folder)
        -> MessagesClient.MessageContent? {
        openedMessages.content(of: message.id, in: folder)
    }

    /// The text of a message from Librus, which counts it as read from then on.
    func fetchContent(of message: MessageItem, in folder: MessagesClient.Folder)
        async throws -> MessagesClient.MessageContent {
        let content = try await messages.content(messageId: message.id, folder: folder)
        guard !isClosed else { throw CancellationError() }
        openedMessages.keep(content, of: message.id, in: folder)
        openedMessages.save(account: account.login)
        return content
    }

    // MARK: - Attachments

    /// The file, when it has been fetched before.
    func storedFile(of attachment: MessagesClient.Attachment) -> URL? {
        AttachmentFiles.stored(attachment, account: account.login)
    }

    func fetchFile(of attachment: MessagesClient.Attachment) async throws -> URL {
        let fetched = try await messages.download(attachment)
        guard !isClosed else {
            try? FileManager.default.removeItem(at: fetched.file)
            throw CancellationError()
        }
        return try AttachmentFiles.keep(fetched.file, name: fetched.name, for: attachment,
                                        account: account.login)
    }

    // MARK: - Writing

    func draft(_ key: MessageDraft.Key) -> MessageDraft? { drafts[key.name] }

    /// nil, or a draft with nothing in it, removes the one kept so far.
    func keepDraft(_ draft: MessageDraft?, for key: MessageDraft.Key) {
        let kept = draft.flatMap { $0.isEmpty ? nil : $0 }
        guard !isClosed, drafts[key.name] != kept else { return }
        drafts[key.name] = kept
        Cache.save(drafts, as: draftsCacheName)
    }

    /// Sends a message. Returns nil on success, or an error message to show.
    func sendMessage(to recipientIDs: [String], subject: String, body: String,
                     category: MessagesClient.RecipientCategory?) async -> String? {
        do {
            let cat = category.map { (field: "adresat", id: $0.id) }
            try await messages.send(recipientLoginIds: recipientIDs, subject: subject, body: body,
                                    recipientField: "DoKogo[]", category: cat)
            // Not awaited: the message is gone, and a form that stays open while the
            // folder reloads invites sending it again.
            Task { await loadSentMessages() }
            return nil
        } catch {
            // It may have gone out after all; "Wysłane" is where the parent will look.
            if case .messageNotConfirmed? = error as? APIError { Task { await loadSentMessages() } }
            return report(error)
        }
    }

    /// Step 1 of composing: recipient categories (Nauczyciele, Wychowawcy…).
    func loadRecipientCategories() async
        -> (categories: [MessagesClient.RecipientCategory], error: String?) {
        do {
            return (try await messages.recipientCategories(), nil)
        } catch {
            return ([], (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Step 2: the people inside a category.
    func loadRecipients(in category: MessagesClient.RecipientCategory)
        async -> (list: MessagesClient.RecipientList?, error: String?) {
        do {
            return (try await messages.recipients(in: category), nil)
        } catch {
            return (nil, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - Read tracking (announcements)

    func isAnnouncementRead(_ item: AnnouncementItem) -> Bool {
        item.wasReadOnServer || readAnnouncementIDs.contains(item.id)
    }

    func markAnnouncementRead(_ item: AnnouncementItem) {
        setAnnouncementRead(item, read: true)
    }

    func setAnnouncementRead(_ item: AnnouncementItem, read: Bool) {
        if read { readAnnouncementIDs.insert(item.id) } else { readAnnouncementIDs.remove(item.id) }
        saveCache()
        // Mirror the "read" flag to Librus so the website agrees. Best-effort:
        // a failure just leaves it read locally (the previous behaviour).
        if read, !item.wasReadOnServer {
            Task { await api.markAnnouncementReadOnServer(id: item.id) }
        }
    }

    var unreadAnnouncementCount: Int {
        announcements.filter { !isAnnouncementRead($0) }.count
    }

    var unreadMessageCount: Int { unreadMessageCountLocal }

    /// What waits for this child's parents, for the family list on the Pulpit.
    var unread: UnreadItem.Source {
        UnreadItem.Source(account: account,
                          messages: messagesInbox.filter { !isMessageRead($0) },
                          announcements: announcements.filter { !isAnnouncementRead($0) })
    }

    func isRead(_ content: UnreadItem.Content) -> Bool {
        switch content {
        case .message(let message): return isMessageRead(message)
        case .announcement(let item): return isAnnouncementRead(item)
        }
    }

    func markRead(_ content: UnreadItem.Content) {
        guard !isRead(content) else { return }
        switch content {
        case .message(let message): setMessageRead(message, read: true)
        case .announcement(let item): markAnnouncementRead(item)
        }
    }

    func events(on day: Date) -> [CalendarEvent] {
        events.filter { event in event.date.map { LibrusDate.isSameDay($0, day) } ?? false }
    }

    // MARK: - Joining helpers

    private static func joinGrades(_ grades: [RawGrade], names: Lookups) -> [SubjectGrades] {
        var bySubject: [Int: SubjectGrades] = [:]
        for g in grades {
            let subjId = g.subject?.id ?? -1
            let subjName = names.subjects[subjId] ?? "Inne"
            let category = names.gradeCategories[g.category?.id]
            let kind: GradeKind
            if g.isSemesterProposition { kind = .semesterProposed }
            else if g.isSemester { kind = .semesterFinal }
            else if g.isFinalProposition { kind = .yearProposed }
            else if g.isFinal { kind = .yearFinal }
            else { kind = .normal }

            let value = GradeMath.numericValue(of: g.grade)
            let weight: Double = {
                let s = g.grade.trimmingCharacters(in: .whitespaces).lowercased()
                if ["+", "-", "np", "bz"].contains(s) { return 0 }
                return category?.weight ?? 0
            }()

            let comment = g.commentIds.compactMap { names.gradeComments[$0] }
                .filter { !$0.isEmpty }.joined(separator: " • ")

            let item = GradeItem(
                id: g.id, raw: g.grade, value: value, weight: weight,
                semester: g.semester, kind: kind,
                categoryName: category?.name ?? "",
                teacherName: names.users[g.addedBy?.id] ?? "",
                subjectId: subjId, subjectName: subjName,
                date: LibrusDate.fromISO(g.addDate),
                comment: comment.isEmpty ? nil : comment
            )
            bySubject[subjId, default: SubjectGrades(subjectId: subjId, subjectName: subjName, grades: [])]
                .grades.append(item)
        }
        return bySubject.values
            .map { var s = $0; s.grades.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }; return s }
            .sorted { $0.subjectName.localizedCaseInsensitiveCompare($1.subjectName) == .orderedAscending }
    }

    private static func joinAttendance(
        _ atts: [RawAttendance], names: Lookups
    ) -> (AttendanceSummary, [AttendanceItem]) {
        var summary = AttendanceSummary()
        var items: [AttendanceItem] = []
        for a in atts {
            let type = names.attendanceTypes[a.type?.id]
            let kind = type?.kind ?? .presentCustom
            summary.counts[kind, default: 0] += 1

            items.append(AttendanceItem(
                id: a.id, kind: kind,
                typeName: type?.name ?? "Nieznany",
                typeShort: type?.short ?? "?",
                colorHex: type?.colorHex,
                date: LibrusDate.fromYMD(a.date),
                lessonNo: a.lessonNo,
                subjectName: names.subjects[names.lessonSubjects[a.lesson?.id]],
                semester: a.semester
            ))
        }
        items.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return (summary, items)
    }

    // MARK: - Widget feed

    private func publishToWidget() {
        SharedStore.publishTimetable(upcomingDays(), student: account.shortName)
        WidgetRefresher.reload()
    }

    private func upcomingDays() -> [SharedStore.WidgetTimetable.Day] {
        let today = LibrusDate.today
        let allDays = timetableWeeks.values.flatMap { $0 }
            .filter { $0.date >= today && $0.date < LibrusDate.addDays(7, to: today) }
            .sorted { $0.date < $1.date }
        return allDays.prefix(5).map { day in
            SharedStore.WidgetTimetable.Day(
                date: day.date,
                lessons: day.entries.map { e in
                    SharedStore.WidgetTimetable.Lesson(
                        id: e.id, lessonNo: e.lessonNo, start: e.start, end: e.end,
                        subject: e.subject, room: e.classroom,
                        isCancelled: e.isCancelled, isSubstitution: e.isSubstitution,
                        roomChanged: e.roomChanged, note: e.note
                    )
                }
            )
        }
    }

    // MARK: - Message read tracking

    func isMessageRead(_ m: MessageItem) -> Bool {
        m.readDateServer != nil || readMessageIDs.contains(m.id)
    }

    func setMessageRead(_ m: MessageItem, read: Bool) {
        if read { readMessageIDs.insert(m.id) } else { readMessageIDs.remove(m.id) }
        saveCache()
    }

    var unreadMessageCountLocal: Int {
        messagesInbox.filter { !isMessageRead($0) }.count
    }
}
