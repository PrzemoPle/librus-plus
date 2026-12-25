import Foundation

/// Outcome of a request that must not stop the rest of a sync.
enum Fetched<Value> {
    case value(Value)
    /// Librus answered, just not with this data (module off, no access).
    case unavailable
    /// No usable answer — what is on the phone may be out of date.
    case failed

    var value: Value? {
        if case .value(let value) = self { return value }
        return nil
    }

    var hasFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

/// Typed wrappers over `LibrusSession.authorizedData` — one method per endpoint,
/// each returning decoded raw models. No joining happens here.
///
/// `me()` and `timetable()` throw. Every other call reports a `Fetched`: an empty
/// `.value` means "Librus genuinely has nothing here", anything else means "keep
/// whatever we cached".
struct LibrusAPI {
    let session: LibrusSession
    /// Synergia login of the child this instance queries; nil = the selected one.
    let account: String?

    init(session: LibrusSession, account: String? = nil) {
        self.session = session
        self.account = account
    }

    private static let decoder = JSONDecoder()

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let data = try await session.authorizedData(path: path, account: account)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("\(path): \(error)")
        }
    }

    private func fetch<T: Decodable, Value>(
        _ path: String, as type: T.Type, _ pick: (T) -> Value?
    ) async -> Fetched<Value> {
        do {
            guard let value = pick(try await get(path, as: type)) else { return .unavailable }
            return .value(value)
        } catch {
            return APIError.leavesDataUnknown(error) ? .failed : .unavailable
        }
    }

    func me() async throws -> RawMe {
        try await get(Librus.Path.me, as: RawMeResponse.self).me
    }

    func subjects() async -> Fetched<[RawSubject]> {
        await fetch(Librus.Path.subjects, as: RawSubjectsResponse.self) { $0.subjects }
    }

    func users() async -> Fetched<[RawUser]> {
        await fetch(Librus.Path.users, as: RawUsersResponse.self) { $0.users }
    }

    func classrooms() async -> Fetched<[RawClassroom]> {
        await fetch(Librus.Path.classrooms, as: RawClassroomsResponse.self) { $0.classrooms }
    }

    func grades() async -> Fetched<[RawGrade]> {
        await fetch(Librus.Path.grades, as: RawGradesResponse.self) { $0.grades }
    }

    func gradeCategories() async -> Fetched<[RawGradeCategory]> {
        await fetch(Librus.Path.gradeCategories, as: RawGradeCategoriesResponse.self) { $0.categories }
    }

    func gradeComments() async -> Fetched<[RawGradeComment]> {
        await fetch(Librus.Path.gradeComments, as: RawGradeCommentsResponse.self) { $0.comments }
    }

    func lessons() async -> Fetched<[RawLessonDef]> {
        await fetch(Librus.Path.lessons, as: RawLessonsResponse.self) { $0.lessons }
    }

    func attendances() async -> Fetched<[RawAttendance]> {
        await fetch(Librus.Path.attendances, as: RawAttendancesResponse.self) { $0.attendances }
    }

    func attendanceTypes() async -> Fetched<[RawAttendanceType]> {
        await fetch(Librus.Path.attendanceTypes, as: RawAttendanceTypesResponse.self) { $0.types }
    }

    func announcements() async -> Fetched<[RawAnnouncement]> {
        await fetch(Librus.Path.schoolNotices, as: RawAnnouncementsResponse.self) { $0.announcements }
    }

    func school() async -> Fetched<RawSchool> {
        await fetch(Librus.Path.schools, as: RawSchoolResponse.self) { $0.school }
    }

    func classes() async -> Fetched<RawStudentClass> {
        await fetch(Librus.Path.classes, as: RawClassesResponse.self) { $0.studentClass }
    }

    func notes() async -> Fetched<[RawNote]> {
        await fetch(Librus.Path.notes, as: RawNotesResponse.self) { $0.notes }
    }

    func noteCategories() async -> Fetched<[RawNoteCategory]> {
        await fetch(Librus.Path.noteCategories, as: RawNoteCategoriesResponse.self) { $0.categories }
    }

    func events() async -> Fetched<[RawEvent]> {
        await fetch(Librus.Path.events, as: RawEventsResponse.self) { $0.events }
    }

    func eventCategories() async -> Fetched<[RawEventCategory]> {
        await fetch(Librus.Path.eventCategories, as: RawEventCategoriesResponse.self) { $0.categories }
    }

    func timetable(weekStart: Date) async throws -> [String: [[RawLesson]]] {
        let path = Librus.Path.timetable(weekStart: LibrusDate.ymdString(weekStart))
        return try await get(path, as: RawTimetableResponse.self).days
    }

    /// Best-effort: tell Librus a school notice was read so the website reflects it
    /// too. Tries the dedicated marker, then falls back to fetching the detail
    /// (which marks it read on some Synergia instances). Never throws.
    func markAnnouncementReadOnServer(id: String) async {
        let marker = "\(Librus.Path.schoolNotices)/MarkAsRead/\(id)"
        if (try? await session.authorizedData(path: marker, method: "POST", account: account)) != nil { return }
        _ = try? await session.authorizedData(path: "\(Librus.Path.schoolNotices)/\(id)", account: account)
    }
}
