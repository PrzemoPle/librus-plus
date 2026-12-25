import Foundation

/// One Librus dictionary (id -> what the app shows for it).
struct LookupTable<Value: Codable & Equatable>: Codable, Equatable {
    private(set) var values: [Int: Value]
    /// False when the latest refresh of this table failed and `values` is what we
    /// remembered from before.
    private(set) var isFresh = true

    private enum CodingKeys: String, CodingKey { case values }

    init(_ values: [Int: Value] = [:]) { self.values = values }

    subscript(id: Int?) -> Value? { id.flatMap { values[$0] } }

    /// Takes over a successful answer; keeps the remembered values otherwise. An
    /// empty list never wipes known names — it is a hiccup, not a school without
    /// subjects.
    mutating func update<Raw>(from fetched: Fetched<[Raw]>, _ entry: (Raw) -> (Int, Value)) {
        isFresh = !fetched.hasFailed
        if let list = fetched.value, !list.isEmpty {
            values = Dictionary(list.map(entry), uniquingKeysWith: { first, _ in first })
        }
    }

    /// Whether data that refers to `ids` can be shown correctly. After a failed
    /// refresh an unknown id would come out as "Inne" or lose its weight.
    func canResolve(_ ids: [Int?]) -> Bool {
        isFresh || ids.allSatisfy { $0 == nil || self[$0] != nil }
    }
}

/// Every dictionary the core data is joined with. Kept on the phone, because one
/// endpoint having a bad moment must not turn "Matematyka, waga 5" into "Inne".
struct Lookups: Codable, Equatable {
    struct GradeCategory: Codable, Equatable {
        var name: String
        var weight: Double
    }

    struct AttendanceType: Codable, Equatable {
        var name: String
        var short: String
        var colorHex: String?
        var kind: AttendanceKind
    }

    var subjects = LookupTable<String>()
    var users = LookupTable<String>()
    var gradeCategories = LookupTable<GradeCategory>()
    var gradeComments = LookupTable<String>()
    /// Lesson definition id -> subject id.
    var lessonSubjects = LookupTable<Int>()
    var attendanceTypes = LookupTable<AttendanceType>()
    var noteCategories = LookupTable<String>()
    var eventCategories = LookupTable<String>()
    /// The timetable often gives only `Classroom.Id`.
    var classrooms = LookupTable<String>()

    private static func cacheName(_ account: String) -> String { "lookups_\(Cache.safeName(account))" }

    static func load(account: String) -> Lookups? {
        Cache.load(Lookups.self, from: cacheName(account))
    }

    func save(account: String) { Cache.save(self, as: Self.cacheName(account)) }
}
