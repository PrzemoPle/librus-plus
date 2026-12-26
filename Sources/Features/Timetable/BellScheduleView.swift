import SwiftUI

struct BellScheduleView: View {
    @Environment(DataRepository.self) private var repo
    @ScaledMetric(relativeTo: .headline) private var numberWidth: CGFloat = 26

    private var nowMinutes: Int { LibrusDate.nowMinutesOfDay }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.lg) {
                if repo.bellSchedule.isEmpty {
                    EmptyStateView(systemImage: "bell.slash", title: "Brak rozkładu dzwonków",
                                   message: "Pociągnij w dół, aby odświeżyć.")
                        .padding(.top, Theme.Space.xxl)
                } else {
                    if let school = repo.schoolName, !school.isEmpty {
                        Text(school)
                            .font(.footnote).foregroundStyle(.quiet)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Card(padding: Theme.Space.md) {
                        // Minute tick so the "teraz" badge moves down the list on its own.
                        TimelineView(.everyMinute) { _ in
                            VStack(spacing: 0) {
                                ForEach(Array(repo.bellSchedule.enumerated()), id: \.element.id) { idx, period in
                                    periodRow(period)
                                    if idx < repo.bellSchedule.count - 1 {
                                        Divider().padding(.leading, numberWidth + Theme.Space.md).opacity(0.4)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle("Rozkład dzwonków")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await repo.refreshCore() }
    }

    private func periodRow(_ p: BellPeriod) -> some View {
        let now = isNow(p)
        return HStack(spacing: Theme.Space.md) {
            Text("\(p.number)")
                .font(.headline.weight(.bold))
                .fontDesign(.rounded)
                .frame(width: numberWidth)
                .foregroundStyle(now ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.quiet))
            VStack(alignment: .leading, spacing: 1) {
                LineOrStack {
                    Text("\(p.start) – \(p.end)")
                        .font(.callout.monospacedDigit())
                        .fontWeight(now ? .semibold : .regular)
                } trailing: {
                    if now { TintBadge("teraz") }
                }
                if let len = length(p) {
                    Text("\(len) min").font(.footnote).foregroundStyle(.quiet)
                }
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .accessibilityElement(children: .combine)
    }

    private func isNow(_ p: BellPeriod) -> Bool {
        guard let s = LibrusDate.minutesOfDay(p.start), let e = LibrusDate.minutesOfDay(p.end) else { return false }
        return nowMinutes >= s && nowMinutes < e
    }

    private func length(_ p: BellPeriod) -> Int? {
        guard let s = LibrusDate.minutesOfDay(p.start), let e = LibrusDate.minutesOfDay(p.end), e > s else { return nil }
        return e - s
    }
}
