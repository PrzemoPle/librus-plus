import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Files attached to a message. A tap fetches one and opens it in the system preview,
/// which can also save it or send it on. With no attachments it says they are missing.
struct AttachmentsSection: View {
    @Environment(DataRepository.self) private var repo
    let attachments: [MessagesClient.Attachment]

    @State private var fetching: Set<String> = []
    @State private var problems: [String: String] = [:]
    /// The last one tapped: only that one may open by itself when it arrives.
    @State private var awaited: String?
    @State private var preview: URL?
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 22

    private static let librusWebsite = URL(string: "https://portal.librus.pl/rodzina")!

    var body: some View {
        SectionCard("Załączniki", systemImage: "paperclip") {
            if attachments.isEmpty {
                Text("Według Librusa ta wiadomość ma załącznik, ale aplikacja nie potrafi go odczytać. "
                     + "Otworzysz go na stronie Librusa.")
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
                Link("Otwórz stronę Librusa", destination: Self.librusWebsite)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            ForEach(attachments) { attachment in
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    row(attachment)
                    if let problem = problems[attachment.id] {
                        ErrorBanner(message: problem) { open(attachment) }
                    }
                }
            }
        }
        .quickLookPreview($preview)
    }

    private func row(_ attachment: MessagesClient.Attachment) -> some View {
        let isFetching = fetching.contains(attachment.id)
        return Button { open(attachment) } label: {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: Self.icon(for: attachment.name))
                    .foregroundStyle(.tint)
                    .frame(width: iconWidth)
                Text(attachment.name)
                    .font(.callout)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Theme.Space.sm)
                if isFetching { ProgressView() }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFetching)
        .accessibilityHint(isFetching ? "Trwa pobieranie" : "Otwiera podgląd")
    }

    private static func icon(for name: String) -> String {
        let type = UTType(filenameExtension: (name as NSString).pathExtension)
        return type?.conforms(to: .image) == true ? "photo" : "doc"
    }

    private func open(_ attachment: MessagesClient.Attachment) {
        Haptics.tap()
        problems[attachment.id] = nil
        awaited = attachment.id
        if let file = repo.storedFile(of: attachment) {
            preview = file
            return
        }
        guard fetching.insert(attachment.id).inserted else { return }
        Task {
            defer { fetching.remove(attachment.id) }
            do {
                let file = try await repo.fetchFile(of: attachment)
                if awaited == attachment.id { preview = file }
            } catch {
                problems[attachment.id] = repo.report(error)
            }
        }
    }
}
