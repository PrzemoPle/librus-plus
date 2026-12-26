import Foundation

/// Generic file-backed "already shown to the user" set, keyed by a cache name.
/// Backs the new-grade / new-message / timetable-change notifications: before a
/// baseline is recorded "new" is meaningless, so the first sync just seeds it.
struct SeenItems<Element: Hashable & Codable> {
    private struct Store: Codable {
        var items: [Element]
        var hasBaseline: Bool
    }

    let name: String

    private func load() -> Store {
        Cache.load(Store.self, from: name) ?? Store(items: [], hasBaseline: false)
    }
    private func save(_ store: Store) { Cache.save(store, as: name) }

    var hasBaseline: Bool { load().hasBaseline }

    var items: Set<Element> { Set(load().items) }

    func establishBaseline(_ all: Set<Element>) {
        save(Store(items: Array(all), hasBaseline: true))
    }

    func merge(_ more: Set<Element>) {
        var store = load()
        store.items = Array(Set(store.items).union(more))
        store.hasBaseline = true
        save(store)
    }

    func newOnes(in all: Set<Element>) -> Set<Element> {
        let store = load()
        guard store.hasBaseline else { return [] }
        return all.subtracting(store.items)
    }
}

/// The "seen" sets, scoped to one Synergia account — so opening one child's grades
/// never marks the other child's as seen, and each child gets their own "new"
/// badges and notifications.
struct SeenStores {
    /// Grades the user has looked at — drives the "nowa" badge.
    let grades: SeenItems<Int>
    /// Grades a notification already went out for. Separate from `grades`: being
    /// told about a grade is not the same as having opened it.
    let notifiedGrades: SeenItems<Int>
    let messageIDs: SeenItems<Int>
    let timetableChanges: SeenItems<String>

    init(account: String) {
        let suffix = Cache.safeName(account)
        grades = SeenItems(name: "seen_grades_\(suffix)")
        notifiedGrades = SeenItems(name: "notified_grades_\(suffix)")
        messageIDs = SeenItems(name: "seen_message_ids_\(suffix)")
        timetableChanges = SeenItems(name: "seen_timetable_changes_\(suffix)")
    }

    // MARK: Grades

    /// Grades neither opened in the app nor announced yet.
    func gradesToNotify(in all: Set<Int>) -> Set<Int> {
        grades.newOnes(in: all).subtracting(notifiedGrades.items)
    }

    // MARK: Timetable changes

    /// Room changes joined the tracked kinds in 1.3.3. Until this marker is stored,
    /// the room changes already in the plan are old news, not a dozen notifications.
    private static let tracksRooms = "tracks-rooms"

    func newTimetableChanges(in all: [TimetableChange]) -> [TimetableChange] {
        guard timetableChanges.hasBaseline else { return [] }
        let known = timetableChanges.items
        let roomsTracked = known.contains(Self.tracksRooms)
        return all.filter { change in
            !known.contains(change.signature) && (change.kind != .room || roomsTracked)
        }
    }

    func markTimetableChangesSeen(_ all: [TimetableChange]) {
        timetableChanges.merge(Set(all.map(\.signature)).union([Self.tracksRooms]))
    }
}
