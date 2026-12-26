import SwiftUI

/// The first few rows; the rest on request.
struct ShortList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var limit = 5
    @ViewBuilder let row: (Item) -> Row

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            ForEach(isExpanded ? items : Array(items.prefix(limit))) { row($0) }
            if items.count > limit {
                Button(isExpanded ? "Pokaż mniej" : "Pokaż pozostałe (\(items.count - limit))") {
                    withAnimation(Theme.Motion.standard) { isExpanded.toggle() }
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }
}

/// A grade nobody has looked at yet, and whose it is.
struct NewGrade: Identifiable {
    let account: AccountSummary
    let grade: GradeItem

    var id: String { "\(account.login)-\(grade.id)" }

    /// Newest first across the children.
    @MainActor static func all(in family: [DataRepository]) -> [NewGrade] {
        family.flatMap { repo in repo.unseenGrades.map { NewGrade(account: repo.account, grade: $0) } }
            .sorted { ($0.grade.date ?? .distantPast, $0.grade.id) > ($1.grade.date ?? .distantPast, $1.grade.id) }
    }
}

struct NewGradesCard: View {
    let grades: [NewGrade]
    let childCount: Int
    let open: (NewGrade) -> Void

    var body: some View {
        SectionCard("Nowe oceny", systemImage: "checkmark.seal") {
            ShortList(items: grades) { new in
                Button { open(new) } label: { row(new) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func row(_ new: NewGrade) -> some View {
        let grade = new.grade
        return HStack(spacing: Theme.Space.md) {
            Pill(text: grade.raw, color: gradeColor(for: grade.value))
                .frame(minWidth: 40)
            RowOrColumn(alignment: .center) {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    HStack(spacing: Theme.Space.xs) {
                        SubjectDot(subject: grade.subjectName)
                        Text(grade.subjectName).font(.callout.weight(.medium)).lineLimit(2)
                    }
                    Text(caption(grade)).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let name = FamilyNames.label([new.account], of: childCount) {
                    Text(name).font(.footnote).foregroundStyle(.quiet)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(new))
    }

    private func caption(_ grade: GradeItem) -> String {
        let name = grade.categoryName.isEmpty ? GradeRow.label(for: grade.kind) : grade.categoryName
        return grade.weight > 0 ? "\(name), waga \(GradeMath.formatShort(grade.weight))" : name
    }

    private func accessibilityText(_ new: NewGrade) -> String {
        ["Ocena \(new.grade.raw)", new.grade.subjectName, caption(new.grade),
         FamilyNames.label([new.account], of: childCount)]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// The nearest Terminarz entries after the day the cards above are about.
struct UpcomingCard: View {
    let events: [UpcomingEvent]
    let childCount: Int
    let now: Date
    let open: (UpcomingEvent) -> Void

    var body: some View {
        SectionCard("Nadchodzi", systemImage: "calendar") {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                ForEach(events) { upcoming in
                    Button { open(upcoming) } label: { row(upcoming) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Otwiera ten wpis w terminarzu")
                }
            }
        }
    }

    private func row(_ upcoming: UpcomingEvent) -> some View {
        RowOrColumn {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(upcoming.event.headline)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                let caption = [FamilyNames.label(upcoming.accounts, of: childCount),
                               upcoming.event.detail(lessonNo: upcoming.event.lessonNo)]
                    .compactMap { $0 }.joined(separator: ", ")
                if !caption.isEmpty {
                    Text(caption).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let date = upcoming.event.date {
                Text(UpcomingEvent.when(date, now: now))
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .fixedSize()
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
