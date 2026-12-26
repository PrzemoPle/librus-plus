import Foundation

/// What is known about one made-up child. Subjects and teachers are numbered as in
/// `DemoSchool`; `ago` and `ahead` count school days.
struct DemoChild {
    struct Lesson {
        let no: Int
        let subject: Int
    }

    struct Mark {
        let subject: Int
        let mark: String
        let category: Int
        let ago: Int
        var comment: String?
        var isProposal = false
    }

    struct Absence {
        /// Numbered as Librus does.
        enum Kind: Int {
            case absent = 1, late = 2, excused = 3, released = 4, present = 100
        }

        let ago: Int
        let kind: Kind
        /// Place of the lesson in the day; nil for the whole day.
        var lesson: Int?
    }

    struct Event {
        let content: String
        let category: Int
        var subject: Int?
        let ahead: Int
        var time: String?
    }

    struct Note {
        let text: String
        /// 0 negative, 1 positive, 2 neutral.
        let kind: Int
        let teacher: Int
        let ago: Int
    }

    let login: String
    let firstName: String
    let lastName = "Nowak"
    let classNumber: String
    let classSymbol: String
    let tutor: Int
    /// From Monday to Friday: the number of the first lesson, then the subjects.
    let week: [(first: Int, subjects: [Int])]
    let marks: [Mark]
    let absences: [Absence]
    let events: [Event]
    let notes: [Note]

    func lessons(on date: Date) -> [Lesson] {
        guard let day = Self.weekday(of: date) else { return [] }
        return week[day].subjects.enumerated().map { Lesson(no: week[day].first + $0, subject: $1) }
    }

    /// 0 for Monday, 4 for Friday, nil at the weekend.
    static func weekday(of date: Date) -> Int? {
        let day = (LibrusDate.calendar.component(.weekday, from: date) + 5) % 7
        return day < 5 ? day : nil
    }

    func gradeID(_ index: Int) -> Int { (login == Self.zosia.login ? 1_000 : 2_000) + index }

    // MARK: - The children

    static let all = [zosia, stas]

    static let zosia = DemoChild(
        login: "podglad-zosia", firstName: "Zosia", classNumber: "6", classSymbol: "a", tutor: 1,
        week: [
            (1, [2, 1, 4, 8, 12, 3]),
            (1, [5, 2, 1, 6, 12, 3, 13]),
            (1, [1, 1, 2, 11, 3]),
            (1, [2, 4, 3, 9, 12, 12]),
            (1, [1, 2, 5, 3, 10, 12]),
        ],
        marks: [
            Mark(subject: 2, mark: "5", category: 1, ago: 1, comment: "Ułamki zwykłe i dziesiętne"),
            Mark(subject: 3, mark: "6", category: 5, ago: 1, comment: "Prezentacja o Londynie"),
            Mark(subject: 1, mark: "4", category: 1, ago: 3, comment: "Wypracowanie: opis przeżyć"),
            Mark(subject: 4, mark: "3+", category: 1, ago: 6),
            Mark(subject: 5, mark: "5", category: 2, ago: 7),
            Mark(subject: 2, mark: "4+", category: 2, ago: 9),
            Mark(subject: 8, mark: "6", category: 5, ago: 10),
            Mark(subject: 1, mark: "5", category: 3, ago: 12),
            Mark(subject: 6, mark: "4", category: 1, ago: 13),
            Mark(subject: 3, mark: "5", category: 2, ago: 15),
            Mark(subject: 12, mark: "5", category: 3, ago: 16),
            Mark(subject: 4, mark: "4", category: 3, ago: 19),
            Mark(subject: 1, mark: "4-", category: 2, ago: 22),
            Mark(subject: 9, mark: "6", category: 5, ago: 23),
            Mark(subject: 3, mark: "5-", category: 1, ago: 25),
            Mark(subject: 2, mark: "3", category: 1, ago: 27, comment: "Do poprawy w ciągu dwóch tygodni"),
            Mark(subject: 4, mark: "np", category: 2, ago: 29),
            Mark(subject: 5, mark: "4", category: 1, ago: 30),
            Mark(subject: 6, mark: "5", category: 3, ago: 32),
            Mark(subject: 2, mark: "5", category: 4, ago: 34),
            Mark(subject: 2, mark: "4", category: 6, ago: 2, isProposal: true),
            Mark(subject: 3, mark: "5", category: 6, ago: 2, isProposal: true),
        ],
        absences: [
            Absence(ago: 3, kind: .late, lesson: 0),
            Absence(ago: 5, kind: .absent, lesson: 4),
            Absence(ago: 7, kind: .excused), Absence(ago: 8, kind: .excused),
            Absence(ago: 21, kind: .released, lesson: 3),
        ],
        events: [
            Event(content: "Present Perfect, czasowniki nieregularne", category: 2, subject: 3, ahead: 0),
            Event(content: "Lektura: rozdziały 1–6", category: 1, subject: 1, ahead: 2),
            Event(content: "Wyjście do teatru, zbiórka o 8:15", category: 3, ahead: 4, time: "08:15:00"),
            Event(content: "Zebranie z rodzicami", category: 4, ahead: 6, time: "17:30:00"),
            Event(content: "Pole powierzchni figur, dział 4", category: 1, subject: 2, ahead: 8),
            Event(content: "Starożytny Rzym", category: 1, subject: 4, ahead: -8),
        ],
        notes: [
            Note(text: "Pomoc koledze w przygotowaniu projektu.", kind: 1, teacher: 3, ago: 4),
            Note(text: "Rozmowy podczas lekcji mimo upomnień.", kind: 0, teacher: 9, ago: 13),
            Note(text: "Udział w szkolnym konkursie recytatorskim.", kind: 2, teacher: 1, ago: 20),
        ])

    static let stas = DemoChild(
        login: "podglad-stas", firstName: "Staś", classNumber: "4", classSymbol: "b", tutor: 5,
        week: [
            (2, [1, 2, 7, 3, 12]),
            (1, [2, 1, 1, 12, 10]),
            (1, [1, 2, 3, 8]),
            (2, [7, 7, 2, 1, 12]),
            (1, [1, 2, 3, 9, 9]),
        ],
        marks: [
            Mark(subject: 1, mark: "5", category: 2, ago: 1, comment: "Dyktando: ó i u"),
            Mark(subject: 2, mark: "4", category: 1, ago: 4, comment: "Dodawanie i odejmowanie pisemne"),
            Mark(subject: 7, mark: "6", category: 5, ago: 5, comment: "Model układu pokarmowego"),
            Mark(subject: 3, mark: "4+", category: 2, ago: 8),
            Mark(subject: 12, mark: "6", category: 3, ago: 11),
            Mark(subject: 2, mark: "5-", category: 2, ago: 14),
            Mark(subject: 1, mark: "4", category: 1, ago: 17),
            Mark(subject: 8, mark: "5", category: 5, ago: 18),
            Mark(subject: 9, mark: "5", category: 5, ago: 20),
            Mark(subject: 3, mark: "5", category: 3, ago: 24),
            Mark(subject: 7, mark: "3", category: 1, ago: 26),
            Mark(subject: 10, mark: "5", category: 3, ago: 28),
        ],
        absences: [
            Absence(ago: 10, kind: .excused),
            Absence(ago: 16, kind: .late, lesson: 0),
        ],
        events: [
            Event(content: "Przynieść strój na wychowanie fizyczne", category: 5, ahead: 0),
            Event(content: "Tabliczka mnożenia do 100", category: 2, subject: 2, ahead: 1),
            Event(content: "Wyjście do teatru, zbiórka o 8:15", category: 3, ahead: 4, time: "08:15:00"),
            Event(content: "Zebranie z rodzicami", category: 4, ahead: 6, time: "17:30:00"),
            Event(content: "Krajobraz najbliższej okolicy", category: 1, subject: 7, ahead: 7),
        ],
        notes: [
            Note(text: "Wzorowe przygotowanie do lekcji.", kind: 1, teacher: 5, ago: 9),
        ])
}
