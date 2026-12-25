import Foundation

/// Messages of one child that a parent has opened, kept on the phone so they open
/// again without internet. Others are never fetched ahead: Librus marks a message as
/// read the moment its text is asked for.
struct OpenedMessages: Codable {
    static let limit = 300

    private struct Entry: Codable {
        let key: String
        let content: MessagesClient.MessageContent
    }

    /// Longest untouched first.
    private var entries: [Entry] = []

    func content(of id: Int, in folder: MessagesClient.Folder) -> MessagesClient.MessageContent? {
        let key = Self.key(id, folder)
        return entries.last { $0.key == key }?.content
    }

    mutating func keep(_ content: MessagesClient.MessageContent, of id: Int, in folder: MessagesClient.Folder) {
        let key = Self.key(id, folder)
        entries.removeAll { $0.key == key }
        entries.append(Entry(key: key, content: content))
        entries.removeFirst(max(entries.count - Self.limit, 0))
    }

    private static func key(_ id: Int, _ folder: MessagesClient.Folder) -> String {
        "\(folder.rawValue)-\(id)"
    }

    // MARK: - On the phone

    static func load(account: String) -> OpenedMessages {
        Cache.load(OpenedMessages.self, from: fileName(account)) ?? OpenedMessages()
    }

    func save(account: String) {
        Cache.save(self, as: Self.fileName(account))
    }

    private static func fileName(_ account: String) -> String { "opened_\(Cache.safeName(account))" }
}

extension MessagesClient.MessageContent {
    /// Whether the remembered text is all there is to see. Read receipts of a sent
    /// message keep changing, and attachments the list promises may have been missed.
    func isComplete(for message: MessageItem, in folder: MessagesClient.Folder) -> Bool {
        folder == .received && !(message.hasAttachments && attachments.isEmpty)
    }
}
