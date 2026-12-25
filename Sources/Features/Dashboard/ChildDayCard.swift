import SwiftUI

/// One child's day: hours, what is on now or first, and whatever differs from the
/// regular plan. Each line leads to the place it talks about.
struct ChildDayCard: View {
    let repo: DataRepository
    let day: Date
    let now: Date
    let open: (PulpitTarget) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                switch repo.dayPlan(on: day) {
                case .checking:
                    header(hours: nil) {
                        HStack(spacing: Theme.Space.sm) {
                            ProgressView().controlSize(.small)
                            Text("Sprawdzam plan…")
                        }
                    }
                    noteRows(DayNote.all(entries: [], events: repo.events(on: day)))
                case .unavailable(let error):
                    header(hours: nil) { Text("Nie udało się pobrać planu") }
                    // With no connection the banner on top says why and can retry.
                    if error != repo.lastError { retry(error) }
                    noteRows(DayNote.all(entries: [], events: repo.events(on: day)))
                case .known(let entries):
                    known(DayLessons(all: entries, on: day, now: now))
                }
            }
        }
    }

    // MARK: - Lessons

    @ViewBuilder private func known(_ lessons: DayLessons) -> some View {
        let notes = DayNote.all(entries: lessons.all, events: repo.events(on: day))
        let staleWarning = repo.timetableWarning(weekStart: LibrusDate.weekStart(of: day))

        header(hours: lessons.hours) {
            if lessons.headline == .allCancelled {
                Text(lessons.summary).fontWeight(.semibold).foregroundStyle(Color.negative)
            } else {
                Text(lessons.summary)
            }
        }
        noteRows(notes.filter { !$0.isOver(at: lessons.nowMinutes) })
        if let staleWarning {
            Label(staleWarning, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Color.warning)
        } else if notes.isEmpty, lessons.hours != nil, lessons.headline != .finished {
            // Only for a plan known to be fresh.
            NoteLine(systemImage: "checkmark", tint: .secondary, title: "Bez zmian w planie", isQuiet: true)
        }
    }

    private func header<Summary: View>(
        hours: String?, @ViewBuilder summary: () -> Summary
    ) -> some View {
        Button { open(.plan(day: day)) } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                // Side by side while it fits, one under the other in large type.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.md) {
                        name
                        Spacer(minLength: Theme.Space.sm)
                        hoursLabel(hours)
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        name
                        hoursLabel(hours)
                    }
                }
                summary()
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Otwiera plan lekcji")
    }

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Text(repo.account.shortName).font(.headline)
            if let className = repo.schoolYear.className {
                Text(className).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder private func hoursLabel(_ hours: String?) -> some View {
        if let hours {
            Text(hours)
                .font(.title3.weight(.bold).monospacedDigit())
                .lineLimit(1)
        }
    }

    // MARK: - Changes and Terminarz

    @ViewBuilder private func noteRows(_ notes: [DayNote]) -> some View {
        ForEach(notes) { note in
            Button {
                open(note.eventID.map { .event(id: $0) } ?? .plan(day: day))
            } label: {
                NoteLine(systemImage: note.kind.systemImage, tint: note.kind.tint,
                         title: note.title, detail: note.detail)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(note.eventID == nil ? "Otwiera plan lekcji" : "Otwiera ten wpis w terminarzu")
        }
    }

    private func retry(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(error)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Spróbuj ponownie") {
                Task { await repo.loadTimetable(weekStart: LibrusDate.weekStart(of: day)) }
            }
            .font(.footnote.weight(.semibold))
        }
    }
}

/// Icon, a coloured line and a quiet one below it.
private struct NoteLine: View {
    let systemImage: String
    let tint: Color
    let title: String
    var detail: String?
    /// "Bez zmian" is an answer, not news.
    var isQuiet = false

    @ScaledMetric(relativeTo: .callout) private var iconWidth: CGFloat = 22

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title)
                    .font(isQuiet ? .subheadline : .callout.weight(.semibold))
                    .foregroundStyle(tint)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private extension DayNote.Kind {
    var systemImage: String {
        switch self {
        case .cancelled: return "xmark.circle.fill"
        case .substitution: return "arrow.triangle.2.circlepath"
        case .moved: return "arrow.turn.up.right"
        case .room: return "arrow.left.arrow.right"
        case .test: return "pencil"
        case .event: return "calendar"
        }
    }

    var tint: Color {
        switch self {
        case .cancelled: return .negative
        case .substitution, .room, .test: return .warning
        case .moved: return .info
        case .event: return .primary
        }
    }
}
