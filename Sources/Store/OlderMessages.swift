import Foundation

/// The pages of a folder below the newest one. Kept apart from it, because only the
/// newest page is remembered between launches, counted as unread and announced.
struct OlderMessages: Equatable {
    /// Rows Librus puts on one page.
    static let pageSize = 50

    private(set) var items: [MessageItem] = []
    /// Counted from 0, like in Librus; 0 is the newest page.
    private(set) var nextPage = 1
    private(set) var hasMore = false

    /// The newest page came in again and may have pushed some messages one page down.
    mutating func newestPageChanged(from old: [MessageItem], to new: [MessageItem], pageCount: Int?) {
        if nextPage > 1 {
            let current = Set(new.map(\.id))
            if let lastKept = old.lastIndex(where: { current.contains($0.id) }) {
                items = (old[(lastKept + 1)...] + items).filter { !current.contains($0.id) }
            } else {
                // A whole page of news: what lies between is not known, so start over.
                self = OlderMessages()
            }
        }
        if let pageCount {
            hasMore = nextPage < pageCount
        } else if nextPage == 1 {
            hasMore = new.count >= Self.pageSize
        }
    }

    mutating func append(_ page: [MessageItem], pageCount: Int?, newest: [MessageItem]) {
        let known = Set((newest + items).map(\.id))
        let unknown = page.filter { !known.contains($0.id) }
        items += unknown
        nextPage += 1
        hasMore = pageCount.map { nextPage < $0 } ?? (page.count >= Self.pageSize && !unknown.isEmpty)
    }
}

extension MessageItem {
    /// An undated row is far more likely a brand-new message in a layout we don't
    /// parse yet than an ancient one, so it goes to the top.
    static func newestFirst(_ a: MessageItem, _ b: MessageItem) -> Bool {
        (a.sentDate ?? .distantFuture) > (b.sentDate ?? .distantFuture)
    }
}
