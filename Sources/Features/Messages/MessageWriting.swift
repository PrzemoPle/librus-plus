import Foundation
import Observation

/// A message being written. Stays on the phone as a draft until it is sent or thrown
/// away, so a form closed by accident costs nothing.
@MainActor
@Observable
final class MessageWriting {
    var draft: MessageDraft
    private(set) var isSending = false
    /// Why the last attempt to send failed.
    private(set) var problem: String?

    @ObservationIgnored private let key: MessageDraft.Key
    @ObservationIgnored private let repo: DataRepository
    /// What the form starts with; until it differs there is nothing to keep.
    @ObservationIgnored private let blank: MessageDraft
    /// Sent or thrown away: a late autosave must not bring the draft back.
    @ObservationIgnored private var isSettled = false

    init(_ key: MessageDraft.Key, in repo: DataRepository, blank: MessageDraft = MessageDraft()) {
        self.key = key
        self.repo = repo
        self.blank = blank
        draft = repo.draft(key) ?? blank
    }

    var hasContent: Bool { draft != blank && !draft.isEmpty }

    func keep() {
        guard !isSettled else { return }
        repo.keepDraft(hasContent ? draft : nil, for: key)
    }

    func discard() {
        isSettled = true
        repo.keepDraft(nil, for: key)
    }

    /// True once Librus has confirmed the message. Otherwise it stays as a draft.
    func send(to recipients: [String]) async -> Bool {
        guard !isSending else { return false }
        isSending = true
        defer { isSending = false }
        problem = nil
        keep()
        problem = await repo.sendMessage(to: recipients, subject: draft.subject, body: draft.text,
                                         category: draft.category)
        if problem == nil { discard() }
        return problem == nil
    }
}
