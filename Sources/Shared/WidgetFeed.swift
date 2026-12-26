import Foundation

/// What the app leaves for the widgets: the plan of every child, and who is selected.
struct WidgetFeed: Codable, Equatable {
    struct Lesson: Codable, Hashable, Identifiable {
        var id: String
        var lessonNo: Int
        /// "08:00", as Librus writes it.
        var start: String
        var end: String
        var subject: String
        var room: String?
        var isCancelled = false
        var isSubstitution = false
        /// Missing in the data left by builds before 1.7.0.
        var isMoved: Bool?
        var roomChanged = false
    }

    struct Day: Codable, Hashable {
        var date: Date
        var lessons: [Lesson]
    }

    struct Child: Codable, Equatable, Identifiable {
        var id: String { login }
        let login: String
        var name: String
        /// Every day from the one the plan was fetched on, days without lessons
        /// included, as far as the plan is known.
        var days: [Day] = []
        /// When Librus was last asked for the current week.
        var updated: Date?
    }

    private(set) var children: [Child] = []
    private(set) var selected: String?

    init() {}

    /// A plan of one child whose login is not known.
    init(days: [Day], updated: Date, name: String) {
        children = [Child(login: "", name: name, days: days, updated: updated)]
    }

    /// Makes room for the children linked to the account and forgets the others.
    mutating func link(_ accounts: [(login: String, name: String)], selected: String?) {
        children = accounts.map { account in
            var child = children.first { $0.login == account.login } ?? Child(login: account.login, name: account.name)
            child.name = account.name
            return child
        }
        self.selected = selected
    }

    /// Says nothing about a child who is not linked: a plan that arrives after logging
    /// out must not come back to the Home Screen.
    mutating func update(_ login: String, days: [Day], updated: Date?) {
        guard let index = children.firstIndex(where: { $0.login == login }), let last = days.last?.date else { return }
        // A background refresh asks about fewer weeks than the app. What the app knew
        // about the later ones stays, as long as it follows without a gap.
        let later = children[index].days.filter { $0.date > last }
        let isNext = later.first.map { LibrusDate.days(from: last, to: $0.date) == 1 } ?? false
        children[index].days = days + (isNext ? later : [])
        children[index].updated = updated ?? children[index].updated
    }

    /// The child a widget was set to, or the one selected in the app.
    func child(_ login: String?) -> Child? {
        if let login { return children.first { $0.login == login } }
        return children.first { $0.login == selected } ?? children.first
    }
}
