import SwiftUI

struct AttendanceView: View {
    @Environment(DataRepository.self) private var repo
    @State private var filter: SemesterFilter = .current
    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = 34

    private var items: [AttendanceItem] {
        repo.attendanceItems.filter {
            filter.matches($0.semester ?? repo.currentSemester, current: repo.currentSemester)
        }
    }

    private struct SubjectAttendance: Identifiable {
        /// Stable across redraws — a random id made the rows reshuffle on every one.
        var id: String { subject }
        let subject: String
        let summary: AttendanceSummary
    }

    private var bySubject: [SubjectAttendance] {
        let groups = Dictionary(grouping: items.filter { $0.subjectName != nil }) { $0.subjectName ?? "" }
        return groups
            .map { SubjectAttendance(subject: $0.key, summary: AttendanceSummary($0.value)) }
            .filter { $0.summary.absencesInWords != nil }
            // The name breaks ties: a dictionary hands the groups over in random order.
            .sorted {
                let (a, b) = ($0.summary.absent + $0.summary.belated, $1.summary.absent + $1.summary.belated)
                return a == b
                    ? $0.subject.localizedCaseInsensitiveCompare($1.subject) == .orderedAscending
                    : a > b
            }
    }

    var body: some View {
        let summary = AttendanceSummary(items)
        ScrollView {
            VStack(spacing: Theme.Space.lg) {
                if let problem = repo.problem(with: .attendance) {
                    ErrorBanner(message: problem) { Task { await repo.refreshCore() } }
                }

                SemesterPicker(selection: $filter)
                tiles(summary)

                if summary.latesCountedAsAbsence > 0 {
                    Text("W procencie frekwencji każde 3\u{00A0}spóźnienia liczą się jak 1\u{00A0}nieobecność.")
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !bySubject.isEmpty {
                    SectionCard("Według przedmiotów", systemImage: "list.bullet") {
                        VStack(alignment: .leading, spacing: Theme.Space.md) {
                            ForEach(bySubject) { row in
                                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                                    Text(row.subject).font(.callout)
                                    if let words = row.summary.absencesInWords {
                                        Text(words).font(.footnote).foregroundStyle(.quiet)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }

                if items.isEmpty {
                    EmptyListView(
                        reason: repo.attendanceItems.isEmpty ? repo.emptyReason(for: .attendance) : .known,
                        systemImage: "person.crop.circle.badge.checkmark",
                        title: "Brak wpisów frekwencji")
                        .padding(.top, Theme.Space.xl)
                } else {
                    SectionCard("Wpisy", systemImage: "clock.arrow.circlepath") {
                        // Lazy: a whole year is about a thousand rows.
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                entryRow(item)
                                if idx < items.count - 1 { Divider().opacity(0.4) }
                            }
                        }
                    }
                }
            }
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle("Frekwencja")
        .childSwitcher()
        .childSwipe()
        .refreshable { await repo.refreshCore() }
        .animation(Theme.Motion.quick, value: filter)
    }

    private func tiles(_ summary: AttendanceSummary) -> some View {
        VStack(spacing: Theme.Space.md) {
            RowOrColumn(alignment: .center, spacing: Theme.Space.md) {
                StatTile(value: summary.attendancePercent.map { String(format: "%.0f%%", $0) } ?? "—",
                         label: "Frekwencja", color: .positive, systemImage: "chart.pie.fill")
                StatTile(value: "\(summary.belated)", label: "Spóźnienia",
                         color: attendanceColor(.belated), systemImage: attendanceIcon(.belated))
            }
            .fixedSize(horizontal: false, vertical: true) // both tiles as tall as the taller one
            RowOrColumn(alignment: .center, spacing: Theme.Space.md) {
                StatTile(value: "\(summary.absent)", label: "Nieobecności nieusprawiedliwione",
                         color: attendanceColor(.absent), systemImage: attendanceIcon(.absent))
                StatTile(value: "\(summary.absentExcused)", label: "Nieobecności usprawiedliwione",
                         color: attendanceColor(.absentExcused), systemImage: attendanceIcon(.absentExcused))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func entryRow(_ item: AttendanceItem) -> some View {
        let color = attendanceColor(item.kind)
        return HStack(spacing: Theme.Space.md) {
            Image(systemName: attendanceIcon(item.kind))
                .font(.footnote.weight(.bold))
                .foregroundStyle(color)
                .frame(width: iconSize, height: iconSize)
                .background(color.opacity(0.16), in: Circle())
            RowOrColumn {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(item.subjectName ?? item.typeInWords).font(.callout)
                    if item.subjectName != nil {
                        Text(item.typeInWords).font(.footnote).foregroundStyle(.quiet)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text([item.date?.dayMonthShort, item.lessonNo.map { "lekcja \($0)" }]
                    .compactMap { $0 }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .fixedSize()
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Spoken.attendance(item))
    }
}
