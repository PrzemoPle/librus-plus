import Foundation

/// A message somebody started writing and hasn't sent.
struct MessageDraft: Codable, Equatable {
    /// One draft per message answered, and one new message.
    enum Key: Hashable {
        case newMessage
        case reply(to: Int)

        var name: String {
            switch self {
            case .newMessage: return "new"
            case .reply(let id): return "reply-\(id)"
            }
        }
    }

    var subject = ""
    var text = ""
    var category: MessagesClient.RecipientCategory?
    var people: [MessagesClient.Recipient] = []

    /// Nothing anyone would miss.
    var isEmpty: Bool {
        people.isEmpty && (subject + text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The first thing written, to recognise the draft by.
    var title: String {
        [subject, text, people.map(\.name).joined(separator: ", ")]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
    }
}
