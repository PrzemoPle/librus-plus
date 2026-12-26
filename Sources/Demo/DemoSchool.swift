import Foundation

/// The made-up school, told around the moment the preview was opened: whatever the date,
/// there are lessons ahead, changes in the plan and a test coming. Answers in the shapes
/// of the Librus API, so the preview goes through the same code as real data.
struct DemoSchool {
    /// A lesson that doesn't go as planned.
    enum Change {
        case cancelled
        case substitute(teacher: Int)
        case otherSubject(Int)
        case room(String)
        case moved(from: Date)
    }

    let children = DemoChild.all
    let mailbox: DemoMailbox
    let today: Date
    /// The first day with lessons still ahead: the one the Pulpit opens on.
    let nearest: Date

    init(openedAt now: Date) {
        let today = LibrusDate.calendar.startOfDay(for: now)
        let lastBell = DemoChild.all
            .compactMap { $0.lessons(on: today).last.flatMap { LibrusDate.minutesOfDay(Self.bells[$0.no].to) } }
            .max() ?? 0
        self.today = today
        nearest = LibrusDate.minutes(of: now) < lastBell ? today : Self.schoolDay(1, from: today)
        mailbox = DemoMailbox(openedAt: now)
    }

    func child(_ login: String?) -> DemoChild? { children.first { $0.login == login } }

    var credentials: Credentials {
        let never = Date.distantFuture.timeIntervalSince1970
        return Credentials(
            login: "przykładowe", password: "",
            portal: PortalTokens(accessToken: "podglad", refreshToken: "", expiry: never),
            accounts: children.map {
                .init(login: $0.login, token: $0.login, expiry: never, studentName: "\($0.firstName) \($0.lastName)")
            },
            selectedLogin: children[0].login
        )
    }

    // MARK: - Days

    /// `count` school days after `date`, or before it when negative.
    static func schoolDay(_ count: Int, from date: Date) -> Date {
        var day = date
        var left = abs(count)
        while left > 0 {
            day = LibrusDate.addDays(count > 0 ? 1 : -1, to: day)
            if DemoChild.weekday(of: day) != nil { left -= 1 }
        }
        return day
    }

    private func daysAhead(_ count: Int) -> String { LibrusDate.ymdString(Self.schoolDay(count, from: nearest)) }
    private func daysAgo(_ count: Int) -> String { LibrusDate.ymdString(Self.schoolDay(-count, from: today)) }

    // MARK: - The API

    /// What Librus would answer; nil for an address it doesn't know.
    func records(at path: String, query: String?, of child: DemoChild) -> [String: Any]? {
        switch path {
        case Librus.Path.me:
            return ["Me": ["Account": person(child.firstName, child.lastName),
                           "User": person(child.firstName, child.lastName)]]
        case Librus.Path.subjects:
            return ["Subjects": Self.subjects.map { ["Id": $0.key, "Name": $0.value.name] }]
        case Librus.Path.users:
            return ["Users": Self.teachers.keys.map(teacher)]
        case Librus.Path.classrooms:
            return ["Classrooms": Set(Self.subjects.values.map(\.room)).map(room)]
        case Librus.Path.schools:
            return ["School": ["Name": "Szkoła Podstawowa nr 0", "Town": "Przykładowo",
                               "LessonsRange": Self.bells.map { ["From": $0.from, "To": $0.to] }]]
        case Librus.Path.classes:
            return ["Class": ["Id": 1, "Number": child.classNumber, "Symbol": child.classSymbol,
                              "ClassTutor": ["Id": child.tutor],
                              "BeginSchoolYear": LibrusDate.ymdString(LibrusDate.addDays(-120, to: today)),
                              "EndFirstSemester": LibrusDate.ymdString(LibrusDate.addDays(30, to: today)),
                              "EndSchoolYear": LibrusDate.ymdString(LibrusDate.addDays(180, to: today))]]
        case Librus.Path.grades:
            return ["Grades": child.marks.enumerated().map { grade($1, id: child.gradeID($0)) }]
        case Librus.Path.gradeCategories:
            return ["Categories": Self.gradeCategories.map {
                ["Id": $0.key, "Name": $0.value.name, "Weight": $0.value.weight, "CountToTheAverage": true]
            }]
        case Librus.Path.gradeComments:
            return ["Comments": child.marks.enumerated().compactMap { index, mark in
                mark.comment.map { ["Id": child.gradeID(index), "Text": $0] as [String: Any] }
            }]
        case Librus.Path.lessons:
            return ["Lessons": Self.subjects.map {
                ["Id": $0.key, "Subject": ["Id": $0.key], "Teacher": ["Id": $0.value.teacher]]
            }]
        case Librus.Path.attendances:
            return ["Attendances": attendances(of: child)]
        case Librus.Path.attendanceTypes:
            return ["Types": Self.attendanceTypes.map {
                ["Id": $0.key.rawValue, "Name": $0.value, "Standard": true, "StandardType": ["Id": $0.key.rawValue]]
            }]
        case Librus.Path.schoolNotices:
            return ["SchoolNotices": notices]
        case Librus.Path.events:
            return ["HomeWorks": child.events.enumerated().map { event($1, id: $0 + 1, of: child) }]
        case Librus.Path.eventCategories:
            return ["Categories": Self.eventCategories.map { ["Id": $0.key, "Name": $0.value] }]
        case Librus.Path.notes:
            return ["Notes": child.notes.enumerated().map { index, note in
                ["Id": index + 1, "Text": note.text, "Category": ["Id": note.kind], "Teacher": ["Id": note.teacher],
                 "Date": daysAgo(note.ago), "Positive": note.kind] as [String: Any]
            }]
        case Librus.Path.noteCategories:
            return ["Categories": Self.noteCategories.map { ["Id": $0.key, "CategoryName": $0.value] }]
        case "Timetables":
            let start = query?.replacingOccurrences(of: "weekStart=", with: "")
            return LibrusDate.fromYMD(start).map { ["Timetable": timetable(of: child, week: $0)] }
        case Librus.Path.autoLoginToken:
            return ["Token": "podglad"]
        default:
            // Marking an announcement as read.
            return path.hasPrefix(Librus.Path.schoolNotices) ? [:] : nil
        }
    }

    // MARK: - Plan

    private func timetable(of child: DemoChild, week: Date) -> [String: Any] {
        (0..<7).reduce(into: [:]) { days, offset in
            let date = LibrusDate.addDays(offset, to: week)
            let changes = self.changes(for: child, on: date)
            days[LibrusDate.ymdString(date)] = child.lessons(on: date).enumerated().map { index, lesson in
                [self.lesson(lesson, change: changes[index])]
            }
        }
    }

    /// By the place of the lesson in the day, so they fit whatever weekday it is. The
    /// last lesson of the nearest day stays: it decides when that day is over.
    private func changes(for child: DemoChild, on date: Date) -> [Int: Change] {
        let isFirstChild = child.login == children[0].login
        switch LibrusDate.ymdString(date) {
        case daysAhead(0):
            return isFirstChild ? [0: .cancelled, 2: .substitute(teacher: 8), 3: .room("30")] : [1: .otherSubject(11)]
        case daysAhead(1):
            return isFirstChild ? [4: .cancelled] : [2: .substitute(teacher: 6)]
        case daysAhead(2):
            return isFirstChild ? [1: .moved(from: Self.schoolDay(4, from: nearest))] : [0: .room("30")]
        default:
            return [:]
        }
    }

    private func lesson(_ lesson: DemoChild.Lesson, change: Change?) -> [String: Any] {
        let subject = Self.subjects[lesson.subject]!
        var record: [String: Any] = [
            "LessonNo": "\(lesson.no)", "HourFrom": Self.bells[lesson.no].from, "HourTo": Self.bells[lesson.no].to,
            "Subject": named(lesson.subject), "Teacher": teacher(subject.teacher), "Classroom": room(subject.room),
            "IsSubstitutionClass": false, "IsCanceled": false,
        ]
        switch change {
        case nil:
            break
        case .cancelled:
            record["IsCanceled"] = true
        case .room(let name):
            record["Classroom"] = room(name)
            record["OrgClassroom"] = room(subject.room)
        case .substitute(let id):
            record["IsSubstitutionClass"] = true
            record["Teacher"] = teacher(id)
            record["OrgTeacher"] = teacher(subject.teacher)
        case .otherSubject(let id):
            record["IsSubstitutionClass"] = true
            record["Subject"] = named(id)
            record["Teacher"] = teacher(Self.subjects[id]!.teacher)
            record["OrgSubject"] = named(lesson.subject)
            record["OrgTeacher"] = teacher(subject.teacher)
        case .moved(let day):
            record["IsSubstitutionClass"] = true
            record["OrgDate"] = LibrusDate.ymdString(day)
        }
        return record
    }

    // MARK: - Grades and attendance

    /// Grades a parent has already looked at: all but the freshest.
    func gradesSeenBefore(by child: DemoChild) -> Set<Int> {
        Set(child.marks.indices.filter { child.marks[$0].ago > 1 }.map(child.gradeID))
    }

    private func grade(_ mark: DemoChild.Mark, id: Int) -> [String: Any] {
        ["Id": id, "Grade": mark.mark, "AddDate": "\(daysAgo(mark.ago)) 12:40:00", "Semester": 1,
         "Category": ["Id": mark.category], "Subject": ["Id": mark.subject],
         "AddedBy": ["Id": Self.subjects[mark.subject]!.teacher],
         "IsSemesterProposition": mark.isProposal, "Comments": mark.comment == nil ? [] : [["Id": id]]]
    }

    private static let attendanceDays = 45

    private func attendances(of child: DemoChild) -> [[String: Any]] {
        (1...Self.attendanceDays).flatMap { ago -> [[String: Any]] in
            let date = Self.schoolDay(-ago, from: today)
            return child.lessons(on: date).enumerated().map { index, lesson in
                let kind = child.absences.first { $0.ago == ago && ($0.lesson ?? index) == index }?.kind ?? .present
                return ["Id": "\(ago * 10 + index)", "Lesson": ["Id": lesson.subject], "LessonNo": lesson.no,
                        "Date": LibrusDate.ymdString(date), "Semester": 1, "Type": ["Id": kind.rawValue]]
            }
        }
    }

    // MARK: - Announcements and Terminarz

    private var notices: [[String: Any]] {
        [
            ["Id": "1", "Subject": "Zebrania z rodzicami",
             "Content": "Szanowni Państwo,\nzapraszamy na zebrania klasowe \(LibrusDate.fromYMD(daysAhead(6))!.formattedPL("d MMMM")) o godz. 17:30. "
                 + "Listy sal będą wywieszone przy wejściu.",
             "CreationDate": "\(daysAgo(1)) 08:15:00", "AddedBy": ["Id": 4], "WasRead": false],
            ["Id": "2", "Subject": "Zbiórka książek do biblioteki",
             "Content": "Do końca miesiąca zbieramy książki dla biblioteki szkolnej. Można je zostawiać w sali 8.",
             "CreationDate": "\(daysAgo(6)) 10:00:00", "AddedBy": ["Id": 1], "WasRead": true],
            ["Id": "3", "Subject": "Zajęcia sportowe po lekcjach",
             "Content": "We wtorki i czwartki o 14:35 odbywają się zajęcia z piłki ręcznej. Zapisy u nauczyciela wychowania fizycznego.",
             "CreationDate": "\(daysAgo(14)) 13:20:00", "AddedBy": ["Id": 9], "WasRead": true],
        ]
    }

    private func event(_ event: DemoChild.Event, id: Int, of child: DemoChild) -> [String: Any] {
        var date = Self.schoolDay(event.ahead, from: nearest)
        var record: [String: Any] = ["Id": id, "Content": event.content, "Category": ["Id": event.category],
                                     "CreatedBy": ["Id": event.subject.map { Self.subjects[$0]!.teacher } ?? child.tutor]]
        if let subject = event.subject {
            // The first day from then on that has the subject at all.
            while !child.lessons(on: date).contains(where: { $0.subject == subject }) {
                date = Self.schoolDay(1, from: date)
            }
            record["Subject"] = ["Id": subject]
            record["LessonNo"] = child.lessons(on: date).first { $0.subject == subject }?.no
        }
        if let time = event.time { record["TimeFrom"] = time }
        record["Date"] = LibrusDate.ymdString(date)
        return record
    }

    // MARK: - Records

    private func person(_ first: String, _ last: String) -> [String: Any] { ["FirstName": first, "LastName": last] }
    private func named(_ subject: Int) -> [String: Any] { ["Id": subject, "Name": Self.subjects[subject]!.name] }
    /// Rooms are told apart by name only.
    private func room(_ name: String) -> [String: Any] { ["Id": Int(name) ?? 99, "Name": name] }

    private func teacher(_ id: Int) -> [String: Any] {
        let name = Self.teachers[id]!
        return person(name.first, name.last).merging(["Id": id]) { $1 }
    }

    static let teachers: [Int: (first: String, last: String)] = [
        1: ("Anna", "Wiśniewska"), 2: ("Piotr", "Zieliński"), 3: ("Olga", "Mazur"),
        4: ("Ewa", "Kamińska"), 5: ("Joanna", "Wójcik"), 6: ("Tomasz", "Krawczyk"),
        7: ("Paweł", "Kaczmarek"), 8: ("Katarzyna", "Dąbrowska"), 9: ("Marek", "Lis"),
    ]

    static let subjects: [Int: (name: String, teacher: Int, room: String)] = [
        1: ("Język polski", 1, "8"), 2: ("Matematyka", 2, "12"), 3: ("Język angielski", 3, "14"),
        4: ("Historia", 4, "21"), 5: ("Biologia", 5, "23"), 6: ("Geografia", 6, "24"),
        7: ("Przyroda", 5, "23"), 8: ("Informatyka", 7, "31"), 9: ("Plastyka", 8, "5"),
        10: ("Muzyka", 8, "5"), 11: ("Technika", 7, "31"), 12: ("Wychowanie fizyczne", 9, "sala gimn."),
        13: ("Zajęcia z wychowawcą", 1, "8"),
    ]

    /// By lesson number; the zeroth one starts early.
    static let bells: [(from: String, to: String)] = [
        ("07:10", "07:55"), ("08:00", "08:45"), ("08:55", "09:40"), ("09:50", "10:35"), ("10:50", "11:35"),
        ("11:55", "12:40"), ("12:50", "13:35"), ("13:45", "14:30"), ("14:35", "15:20"),
    ]

    private static let gradeCategories: [Int: (name: String, weight: Int)] = [
        1: ("Sprawdzian", 5), 2: ("Kartkówka", 3), 3: ("Odpowiedź ustna", 2),
        4: ("Praca domowa", 1), 5: ("Projekt", 3), 6: ("Przewidywana śródroczna", 0),
    ]

    private static let attendanceTypes: [DemoChild.Absence.Kind: String] = [
        .absent: "Nieobecność", .late: "Spóźnienie", .excused: "Nieobecność usprawiedliwiona",
        .released: "Zwolnienie", .present: "Obecność",
    ]

    private static let eventCategories = [1: "Sprawdzian", 2: "Kartkówka", 3: "Wycieczka", 4: "Zebranie", 5: "Inne"]
    /// Numbered as Librus counts them: 0 negative, 1 positive, 2 neutral.
    private static let noteCategories = [0: "Zachowanie na lekcji", 1: "Pochwała", 2: "Informacja"]
}
