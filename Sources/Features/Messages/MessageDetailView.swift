import SwiftUI

struct MessageDetailView: View {
    @Environment(DataRepository.self) private var repo
    let message: MessageItem
    var folder: MessagesClient.Folder = .received

    @State private var content: MessagesClient.MessageContent?
    @State private var isLoading = true
    @State private var problem: String?
    /// Goes up with every "Spróbuj ponownie".
    @State private var attempt = 0
    @State private var showReply = false

    /// Whom a reply goes to; nil when Librus doesn't allow one.
    private var recipientID: String? {
        guard folder == .received, let id = content?.senderLoginId, !id.isEmpty else { return nil }
        return id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                header
                Divider().padding(.vertical, Theme.Space.xs)

                if recipientID != nil, let draft = repo.draft(.reply(to: message.id)) {
                    draftCard(draft).padding(.bottom, Theme.Space.sm)
                }
                if let content {
                    LinkedText(content.text.isEmpty ? "(brak treści)" : content.text)
                }
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, Theme.Space.lg)
                }
                if let problem {
                    ErrorBanner(message: problem) { attempt += 1 }
                }
                if let content { extras(of: content) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.lg)
        }
        .screenBackground()
        .navigationTitle(folder == .sent ? "Wysłana" : "Wiadomość")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if recipientID != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReply = true } label: {
                        Label("Odpowiedz", systemImage: "arrowshape.turn.up.left")
                    }
                }
            }
        }
        .sheet(isPresented: $showReply) {
            if let content, let recipientID {
                MessageReplyView(to: message, original: content, recipientID: recipientID, in: repo)
                    .environment(repo)
            }
        }
        .task(id: attempt) { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            Text(message.subject.isEmpty ? "(bez tematu)" : message.subject)
                .font(.title2.weight(.bold))
            LineOrStack(spacing: Theme.Space.md) {
                Label(message.correspondent,
                      systemImage: folder == .sent ? "paperplane.fill" : "person.fill")
                if let date = message.sentDate { Label(date.dayMonthYear, systemImage: "calendar") }
            }
            .font(.footnote)
            .foregroundStyle(.quiet)
        }
    }

    private func draftCard(_ draft: MessageDraft) -> some View {
        Button { showReply = true } label: {
            Card(padding: Theme.Space.md) {
                HStack(spacing: Theme.Space.md) {
                    Image(systemName: "square.and.pencil").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text("Niewysłana odpowiedź").font(.subheadline.weight(.semibold))
                        Text(draft.text.isEmpty ? draft.subject : draft.text)
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Otwiera szkic")
    }

    @ViewBuilder private func extras(of content: MessagesClient.MessageContent) -> some View {
        let isMissingFiles = message.hasAttachments && content.attachments.isEmpty
        // While the message is being fetched again it is too early to call them missing.
        if !content.attachments.isEmpty || (isMissingFiles && !isLoading && problem == nil) {
            AttachmentsSection(attachments: content.attachments).padding(.top, Theme.Space.sm)
        }
        if !content.receipts.isEmpty {
            ReceiptsSection(receipts: content.receipts).padding(.top, Theme.Space.sm)
        }
    }

    /// A message opened before shows at once, also without internet; Librus is asked
    /// only for what may have changed since.
    private func load() async {
        isLoading = true
        problem = nil
        defer { isLoading = false }
        if content == nil { content = repo.openedContent(of: message, in: folder) }
        if let content {
            markRead()
            if content.isComplete(for: message, in: folder) { return }
        }
        do {
            content = try await repo.fetchContent(of: message, in: folder)
            markRead()
        } catch {
            if !Task.isCancelled { problem = repo.report(error) }
        }
    }

    private func markRead() {
        if folder == .received { repo.markRead(.message(message)) }
    }
}

/// Sent messages: who has read it and when.
private struct ReceiptsSection: View {
    let receipts: [MessagesClient.MessageContent.Receipt]

    var body: some View {
        SectionCard("Odczytanie", systemImage: "checkmark.circle") {
            VStack(spacing: Theme.Space.sm) {
                ForEach(receipts) { receipt in
                    LineOrStack {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
                            Image(systemName: receipt.readAt == nil ? "circle" : "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(receipt.readAt == nil ? Color.quiet : Color.positive)
                                .accessibilityHidden(true)
                            Text(receipt.name).font(.callout)
                        }
                    } trailing: {
                        Text(receipt.readAt ?? "nieodczytane")
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
