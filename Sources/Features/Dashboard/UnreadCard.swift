import SwiftUI

/// "Do przeczytania": every child's unread messages and announcements, newest first.
struct UnreadCard: View {
    @Environment(AppState.self) private var app
    @ScaledMetric(relativeTo: .footnote) private var iconWidth: CGFloat = 22
    let now: Date
    let openItem: (UnreadItem) -> Void
    let openList: (MainTab) -> Void

    private var family: [DataRepository] { app.family }

    var body: some View {
        let items = UnreadItem.merged(family.map(\.unread))
        SectionCard("Do przeczytania", systemImage: "envelope") {
            if !items.isEmpty {
                Text("\(items.count)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.tint)
            }
        } content: {
            if items.isEmpty {
                Text(emptyText).font(.subheadline).foregroundStyle(.quiet)
            } else {
                ShortList(items: items) { item in
                    Button { openItem(item) } label: { row(item) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Oznacz jako przeczytane", systemImage: "envelope.open") {
                                withAnimation(Theme.Motion.standard) { app.markRead(item) }
                            }
                        }
                }
                if let inboxProblem {
                    Label(inboxProblem, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.warning)
                }
            }
            links
        }
    }

    private func row(_ item: UnreadItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Image(systemName: item.isMessage ? "envelope.fill" : "megaphone.fill")
                .font(.footnote)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
                .accessibilityLabel(item.isMessage ? "Wiadomość" : "Ogłoszenie")
            RowOrColumn {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(item.title.isEmpty ? "(bez tematu)" : item.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(3)
                    let caption = [item.sender, FamilyNames.label(item.accounts, of: family.count)]
                        .compactMap { $0 }.joined(separator: ", ")
                    if !caption.isEmpty {
                        Text(caption).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let date = item.date {
                    Text(UnreadItem.when(date, now: now))
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                        .fixedSize()
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - When there is nothing, or nothing certain

    /// "Wszystko przeczytane" only after both lists of every child really came in.
    private var emptyText: String {
        let reasons = family.flatMap { [$0.emptyReason(for: .received), $0.emptyReason(for: .announcements)] }
        if reasons.contains(.failed) { return "Nie udało się sprawdzić wiadomości i ogłoszeń." }
        if reasons.contains(.checking) { return "Sprawdzam wiadomości i ogłoszenia…" }
        return "Wszystko przeczytane."
    }

    /// Only what the banner on top doesn't say already.
    private var inboxProblem: String? {
        let failed = family.filter { $0.messagesError != nil && $0.messagesError != $0.lastError }
        guard !failed.isEmpty else { return nil }
        let text = "Nie udało się sprawdzić nowych wiadomości"
        return FamilyNames.label(failed.map(\.account), of: family.count).map { "\(text): \($0)." } ?? "\(text)."
    }

    // MARK: - The full lists

    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.xl) { linkButtons }
            VStack(alignment: .leading, spacing: 0) { linkButtons }
        }
        .padding(.vertical, -Theme.Space.sm) // the buttons are taller than their text
    }

    @ViewBuilder private var linkButtons: some View {
        link("Wszystkie wiadomości", .messages)
        link("Ogłoszenia", .announcements)
    }

    private func link(_ title: String, _ tab: MainTab) -> some View {
        Button { openList(tab) } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tint)
                .lineLimit(1)
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The item opened from the Pulpit, in the account of the first child who has it.
struct UnreadDetailView: View {
    @Environment(AppState.self) private var app
    let item: UnreadItem

    var body: some View {
        if let copy = item.copies.first, let repo = app.repository(of: copy.account) {
            Group {
                switch copy.content {
                case .message(let message): MessageDetailView(message: message)
                case .announcement(let announcement): AnnouncementDetailView(item: announcement)
                }
            }
            .environment(repo)
            .onDisappear {
                // A message whose text never arrived has not been read.
                if item.isMessage, !repo.isRead(copy.content) { return }
                app.markRead(item)
            }
        }
    }
}
