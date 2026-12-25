import SwiftUI

/// The form for writing: a new message and a reply differ only in who it goes to and
/// in what is shown under the text. Sending is confirmed before it leaves the phone.
struct MessageForm<Recipients: View, Footer: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @Bindable var writing: MessageWriting
    let title: String
    let recipientIDs: [String]
    let recipientNames: String
    @ViewBuilder let recipients: Recipients
    @ViewBuilder let footer: Footer

    @State private var confirmsSending = false
    @State private var asksAboutDraft = false

    private var canSend: Bool {
        !recipientIDs.isEmpty && !writing.isSending
            && !writing.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Do") { recipients }
                Section("Temat") {
                    TextField("Temat", text: $writing.draft.subject)
                }
                Section("Treść") {
                    TextEditor(text: $writing.draft.text)
                        .frame(minHeight: 160)
                        .accessibilityLabel("Treść wiadomości")
                }
                if let problem = writing.problem {
                    ErrorBanner(message: problem)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                footer
            }
            .disabled(writing.isSending)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj") {
                        if writing.hasContent { asksAboutDraft = true } else { dismiss() }
                    }
                    .disabled(writing.isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Wyślij") { confirmsSending = true }.disabled(!canSend)
                }
            }
            .overlay {
                if writing.isSending { ProgressView("Wysyłanie…").padding().glassPanel() }
            }
            .confirmationDialog("Wysłać wiadomość?", isPresented: $confirmsSending, titleVisibility: .visible) {
                Button("Wyślij") { send() }
                Button("Anuluj", role: .cancel) {}
            } message: {
                let subject = writing.draft.subject
                Text("Do: \(recipientNames)\nTemat: \(subject.isEmpty ? "(bez tematu)" : subject)")
            }
            .confirmationDialog("Zachować szkic?", isPresented: $asksAboutDraft, titleVisibility: .visible) {
                Button("Zachowaj szkic") {
                    writing.keep()
                    dismiss()
                }
                Button("Usuń szkic", role: .destructive) {
                    writing.discard()
                    dismiss()
                }
                Button("Pisz dalej", role: .cancel) {}
            } message: {
                Text("Zachowany szkic będzie czekał w Wiadomościach.")
            }
        }
        .interactiveDismissDisabled(writing.isSending)
        // After a pause in writing, when the form goes away and when the app does.
        .task(id: writing.draft) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { writing.keep() }
        }
        .onDisappear { writing.keep() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { writing.keep() }
        }
    }

    private func send() {
        Task {
            if await writing.send(to: recipientIDs) {
                Haptics.success()
                dismiss()
            } else {
                Haptics.warning()
            }
        }
    }
}

/// A reply, with the message it answers under the text.
struct MessageReplyView: View {
    let message: MessageItem
    let original: MessagesClient.MessageContent
    let recipientID: String
    @State private var writing: MessageWriting

    init(to message: MessageItem, original: MessagesClient.MessageContent, recipientID: String,
         in repo: DataRepository) {
        self.message = message
        self.original = original
        self.recipientID = recipientID
        let subject = message.subject.lowercased().hasPrefix("re:") ? message.subject : "RE: \(message.subject)"
        _writing = State(initialValue: MessageWriting(
            .reply(to: message.id), in: repo, blank: MessageDraft(subject: subject)))
    }

    var body: some View {
        MessageForm(writing: writing, title: "Odpowiedź", recipientIDs: [recipientID],
                    recipientNames: message.correspondent) {
            Text(message.correspondent)
        } footer: {
            Section("Wiadomość, na którą odpowiadasz") {
                LinkedText(original.text.isEmpty ? "(brak treści)" : original.text)
            }
        }
    }
}
