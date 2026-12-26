import SwiftUI

struct AnnouncementsView: View {
    @Environment(DataRepository.self) private var repo
    @State private var search = ""

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visible: [AnnouncementItem] {
        guard !query.isEmpty else { return repo.announcements }
        return repo.announcements.filter {
            $0.subject.localizedCaseInsensitiveContains(query)
                || $0.content.localizedCaseInsensitiveContains(query)
                || ($0.author?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        List {
            SyncProblemSection(section: .announcements)

            if visible.isEmpty {
                EmptyListView(
                    reason: repo.announcements.isEmpty ? repo.emptyReason(for: .announcements) : .known,
                    systemImage: query.isEmpty ? "megaphone" : "magnifyingglass",
                    title: query.isEmpty ? "Brak ogłoszeń" : "Nic nie znaleziono",
                    message: query.isEmpty ? nil : "Brak ogłoszeń pasujących do „\(query)”."
                )
            }
            ForEach(visible) { item in
                let read = repo.isAnnouncementRead(item)
                NavigationLink {
                    AnnouncementDetailView(item: item)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.md) {
                        UnreadDot(isShown: !read)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.subject.isEmpty ? "(bez tematu)" : item.subject)
                                .font(.callout.weight(read ? .regular : .semibold))
                                .lineLimit(4)
                            LineOrStack {
                                if let author = item.author { Text(author) }
                                if let date = item.date { Text(date.dayMonthYear) }
                            }
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                        }
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Spoken.announcement(item, isUnread: !read))
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        Haptics.soft()
                        repo.setAnnouncementRead(item, read: !read)
                    } label: {
                        Label(read ? "Nieprzeczytane" : "Przeczytane",
                              systemImage: read ? "envelope.badge" : "envelope.open")
                    }
                    .tint(read ? .gray : .accentColor)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appGroupedBackground.ignoresSafeArea())
        .navigationTitle("Ogłoszenia")
        .childSwitcher()
        .searchable(text: $search, prompt: "Temat, treść lub autor")
        .refreshable { await repo.refreshCore() }
        .task { await repo.refreshCoreIfStale() }
    }
}

struct AnnouncementDetailView: View {
    @Environment(DataRepository.self) private var repo
    let item: AnnouncementItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                Text(item.subject.isEmpty ? "(bez tematu)" : item.subject)
                    .font(.title2.weight(.bold))
                LineOrStack(spacing: Theme.Space.md) {
                    if let author = item.author { Label(author, systemImage: "person.fill") }
                    if let date = item.date { Label(date.dayMonthYear, systemImage: "calendar") }
                }
                .font(.footnote)
                .foregroundStyle(.quiet)

                Divider().padding(.vertical, Theme.Space.xs)

                LinkedText(item.content.isEmpty ? "(brak treści)" : item.content)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle("Ogłoszenie")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { repo.markAnnouncementRead(item) }
    }
}
