import SwiftUI

struct MessagesView: View {
    @Environment(AppState.self) private var app
    @Environment(DataRepository.self) private var repo
    @State private var showCompose = false
    @State private var folder: MessagesClient.Folder = .received
    @State private var search = ""
    /// Opened by a tapped notification instead of a tap on the list.
    @State private var requested: MessageItem?

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var items: [MessageItem] {
        let base = repo.messages(in: folder)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.correspondent.localizedCaseInsensitiveContains(query)
                || $0.subject.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Folder", selection: $folder) {
                    Text("Odebrane").tag(MessagesClient.Folder.received)
                    Text("Wysłane").tag(MessagesClient.Folder.sent)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: Theme.Space.xs, leading: 0,
                                          bottom: Theme.Space.sm, trailing: 0))
                .listRowBackground(Color.clear)
            }

            if let error = repo.messagesError {
                Section {
                    ErrorBanner(message: error) { Task { await repo.loadMessages() } }
                        .bareRow()
                }
            }
            if let draft = repo.draft(.newMessage) {
                Section { draftRow(draft) }
            }

            if items.isEmpty {
                if query.isEmpty {
                    EmptyListView(reason: repo.emptyReason(for: folder), systemImage: "envelope",
                                  title: folder == .received ? "Brak wiadomości" : "Brak wysłanych")
                } else {
                    EmptyStateView(systemImage: "magnifyingglass", title: "Nic nie znaleziono",
                                   message: "Brak wiadomości pasujących do „\(query)”.")
                }
            }

            ForEach(items) { row($0) }

            if repo.olderMessages[folder]?.hasMore == true {
                OlderMessagesSection(folder: folder, isSearching: !query.isEmpty)
            }
        }
        .animation(Theme.Motion.quick, value: folder)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appGroupedBackground.ignoresSafeArea())
        .navigationTitle("Wiadomości")
        .childSwitcher()
        .searchable(text: $search, prompt: "Nadawca lub temat")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { compose() } label: {
                    Label("Nowa wiadomość", systemImage: "square.and.pencil")
                }
            }
        }
        .sheet(isPresented: $showCompose) {
            MessageComposeView(in: repo).environment(repo)
        }
        .navigationDestination(item: $requested) { MessageDetailView(message: $0) }
        .refreshable { await repo.loadMessages() }
        .task { await repo.loadMessagesIfStale() }
        .onAppear { openRequestedMessage() }
        .onChange(of: app.focusedMessageID) { openRequestedMessage() }
        .onChange(of: repo.messagesInbox) { openRequestedMessage() }
        .onDisappear { repo.markMessagesSeen() }
    }

    private func row(_ message: MessageItem) -> some View {
        let unread = folder == .received && !repo.isMessageRead(message)
        return NavigationLink {
            MessageDetailView(message: message, folder: folder)
        } label: {
            MessageRow(message: message, isUnread: unread,
                       hasDraft: folder == .received && repo.draft(.reply(to: message.id)) != nil)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if folder == .received {
                Button {
                    Haptics.soft()
                    repo.setMessageRead(message, read: unread)
                } label: {
                    Label(unread ? "Przeczytane" : "Nieprzeczytane",
                          systemImage: unread ? "envelope.open" : "envelope.badge")
                }
                .tint(unread ? .accentColor : .gray)
            }
        }
    }

    private func draftRow(_ draft: MessageDraft) -> some View {
        Button { compose() } label: {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: "square.and.pencil").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text("Niewysłana wiadomość").font(.callout.weight(.semibold))
                    Text(draft.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Otwiera szkic")
    }

    private func compose() {
        Haptics.tap()
        showCompose = true
    }

    /// The message waits in `AppState` until the inbox that contains it is here.
    private func openRequestedMessage() {
        // While the children are being switched, the other child's list is still around.
        guard repo === app.repository, let id = app.focusedMessageID,
              let message = repo.messagesInbox.first(where: { $0.id == id }) else { return }
        app.focusedMessageID = nil
        requested = message
    }
}

private struct MessageRow: View {
    let message: MessageItem
    let isUnread: Bool
    let hasDraft: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.md) {
            Circle()
                .fill(isUnread ? Color.accentColor : Color.clear)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(message.correspondent)
                        .font(.callout.weight(isUnread ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: Theme.Space.sm)
                    if message.hasAttachments {
                        Image(systemName: "paperclip")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Ma załącznik")
                    }
                    if let date = message.sentDate {
                        Text(date.dayMonthShort).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(message.subject.isEmpty ? "(bez tematu)" : message.subject)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if hasDraft {
                    // One text, because a list lays the icon of a `Label` out in a column.
                    Text("\(Image(systemName: "square.and.pencil")) Niewysłana odpowiedź")
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// The end of the list, as long as Librus has more.
private struct OlderMessagesSection: View {
    @Environment(DataRepository.self) private var repo
    let folder: MessagesClient.Folder
    let isSearching: Bool

    var body: some View {
        Section {
            if repo.foldersLoadingOlder.contains(folder) {
                HStack(spacing: Theme.Space.md) {
                    ProgressView()
                    Text("Wczytywanie starszych…").foregroundStyle(.secondary)
                }
            } else if let error = repo.olderMessagesErrors[folder] {
                ErrorBanner(message: error) { load() }.bareRow()
            } else {
                Button("Pokaż starsze") { load() }
            }
        } footer: {
            if isSearching { Text("Przeszukane są tylko wiadomości wczytane do tej pory.") }
        }
    }

    private func load() {
        Task { await repo.loadOlderMessages(in: folder) }
    }
}

private extension View {
    /// For a banner that has a background of its own.
    func bareRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
}
