import SwiftUI

/// A new Synergia message. Librus picks recipients in two steps — first a category
/// (Nauczyciele, Wychowawcy…), then the people inside it — so the picker mirrors that.
struct MessageComposeView: View {
    @Environment(DataRepository.self) private var repo

    @State private var writing: MessageWriting
    @State private var categories: [MessagesClient.RecipientCategory] = []
    @State private var isLoading = true
    @State private var loadProblem: String?

    init(in repo: DataRepository) {
        _writing = State(initialValue: MessageWriting(.newMessage, in: repo))
    }

    var body: some View {
        let people = writing.draft.people
        let names = people.map(\.name).joined(separator: ", ")
        MessageForm(writing: writing, title: "Nowa wiadomość", recipientIDs: people.map(\.id),
                    recipientNames: names) {
            if loadProblem == nil || !people.isEmpty {
                Section("Do") {
                    if !categories.isEmpty {
                        recipientsLink(names)
                    } else if !people.isEmpty {
                        // From a draft: can be sent to right away, but not changed yet.
                        recipientsLabel(names)
                    } else if isLoading {
                        HStack(spacing: Theme.Space.sm) {
                            ProgressView()
                            Text("Wczytywanie…").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let loadProblem {
                ErrorBanner(message: loadProblem) { Task { await loadCategories() } }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        } footer: {
            EmptyView()
        }
        .task { await loadCategories() }
    }

    private func recipientsLink(_ names: String) -> some View {
        NavigationLink {
            CategoryPicker(categories: categories,
                           category: $writing.draft.category,
                           selectedPeople: $writing.draft.people)
                .environment(repo)
        } label: {
            recipientsLabel(names)
        }
    }

    private func recipientsLabel(_ names: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(names.isEmpty ? "Wybierz odbiorców" : names)
                .foregroundStyle(names.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(2)
            if let category = writing.draft.category, !names.isEmpty {
                Text(category.name).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func loadCategories() async {
        isLoading = true
        loadProblem = nil
        let result = await repo.loadRecipientCategories()
        guard !Task.isCancelled else { return }
        categories = result.categories
        loadProblem = result.error
        isLoading = false
    }
}

// MARK: - Step 1: category

private struct CategoryPicker: View {
    @Environment(DataRepository.self) private var repo
    let categories: [MessagesClient.RecipientCategory]
    @Binding var category: MessagesClient.RecipientCategory?
    @Binding var selectedPeople: [MessagesClient.Recipient]

    var body: some View {
        List(categories) { cat in
            NavigationLink {
                PeoplePicker(category: cat,
                             category_: $category,
                             selectedPeople: $selectedPeople)
                    .environment(repo)
            } label: {
                Text(cat.name).lineLimit(2)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appGroupedBackground.ignoresSafeArea())
        .navigationTitle("Kategoria odbiorcy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Step 2: people in that category

private struct PeoplePicker: View {
    @Environment(DataRepository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    let category: MessagesClient.RecipientCategory
    @Binding var category_: MessagesClient.RecipientCategory?
    @Binding var selectedPeople: [MessagesClient.Recipient]

    @State private var people: [MessagesClient.Recipient] = []
    @State private var allowsMultiple = true
    @State private var selected: Set<String> = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var search = ""

    private var filtered: [MessagesClient.Recipient] {
        guard !search.isEmpty else { return people }
        return people.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Group {
            if loading {
                ProgressView("Wczytywanie osób…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if people.isEmpty {
                ScrollView {
                    ErrorBanner(message: errorText ?? "Brak osób w tej kategorii.") { Task { await load() } }
                        .padding(Theme.Space.lg)
                }
            } else {
                List(filtered) { person in
                    Button {
                        Haptics.selection()
                        toggle(person)
                    } label: {
                        HStack(spacing: Theme.Space.md) {
                            Text(person.name)
                                .foregroundStyle(Color.primary)
                                .lineLimit(2)
                            Spacer(minLength: Theme.Space.sm)
                            if selected.contains(person.id) {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .searchable(text: $search, prompt: "Szukaj osoby")
            }
        }
        .background(Color.appGroupedBackground.ignoresSafeArea())
        .navigationTitle(allowsMultiple ? "\(category.name) (\(selected.count))" : category.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onChange(of: selected) { _, _ in publish() }
    }

    private func toggle(_ person: MessagesClient.Recipient) {
        if allowsMultiple {
            if selected.contains(person.id) { selected.remove(person.id) }
            else { selected.insert(person.id) }
        } else {
            selected = [person.id]
            publish()
            dismiss()
        }
    }

    private func publish() {
        category_ = category
        selectedPeople = people.filter { selected.contains($0.id) }
    }

    private func load() async {
        loading = true
        let result = await repo.loadRecipients(in: category)
        guard !Task.isCancelled else { return }
        people = result.list?.people ?? []
        allowsMultiple = result.list?.allowsMultiple ?? true
        errorText = result.error
        // Restore previous ticks if we come back to the same category. Not after a
        // failure: against an empty list they would all be dropped.
        if !people.isEmpty, category_?.id == category.id {
            selected = Set(selectedPeople.map(\.id))
        }
        loading = false
    }
}
