import SwiftUI

struct EventsView: View {
    @Environment(DataRepository.self) private var repo
    @Environment(AppState.self) private var app
    @State private var showPast = false
    @State private var search = ""
    /// Entry the dashboard sent us to — tinted for a moment after scrolling to it.
    @State private var highlightedID: Int?
    /// What "dziś" and "jutro" in the headings refer to.
    @State private var now = Date()

    private static let dayChanged = NotificationCenter.default
        .publisher(for: .NSCalendarDayChanged)
        .receive(on: DispatchQueue.main)

    private static let highlightDuration: Duration = .seconds(2)
    /// Gives the list one layout pass before `scrollTo`, which is a no-op on a
    /// list that hasn't laid its rows out yet.
    private static let scrollDelay: Duration = .milliseconds(250)

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visible: [CalendarEvent] {
        let base = showPast ? repo.events : repo.events.filter { !$0.isPast }
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.content.localizedCaseInsensitiveContains(query)
                || ($0.category?.localizedCaseInsensitiveContains(query) ?? false)
                || ($0.subject?.localizedCaseInsensitiveContains(query) ?? false)
                || ($0.teacher?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var emptyMessage: String? {
        if !query.isEmpty { return "Brak wpisów pasujących do „\(query)”." }
        if repo.events.isEmpty { return nil }
        return "Włącz „Pokaż minione”, aby zobaczyć starsze wpisy."
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                SyncProblemSection(section: .events)

                if visible.isEmpty {
                    EmptyListView(
                        reason: repo.events.isEmpty ? repo.emptyReason(for: .events) : .known,
                        systemImage: query.isEmpty ? "calendar.badge.clock" : "magnifyingglass",
                        title: query.isEmpty ? "Brak wpisów w terminarzu" : "Nic nie znaleziono",
                        message: emptyMessage)
                }

                ForEach(EventDay.grouped(visible)) { day in
                    Section {
                        ForEach(day.events) { ev in
                            row(ev)
                                .id(ev.id)
                                .listRowBackground(highlightedID == ev.id
                                                   ? Color.accentColor.opacity(0.16) : nil)
                        }
                    } header: {
                        Text(day.title(now: now))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.appGroupedBackground.ignoresSafeArea())
            .navigationTitle("Terminarz")
            .childSwitcher()
            .childSwipe()
            .searchable(text: $search, prompt: "Opis, kategoria, przedmiot")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Pokaż minione", isOn: $showPast.animation(Theme.Motion.quick))
                    } label: {
                        Label("Filtr", systemImage: showPast
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .refreshable { await repo.refreshCore() }
            .task { await repo.refreshCoreIfStale() }
            .onReceive(Self.dayChanged) { _ in now = Date() }
            .onAppear {
                now = Date()
                focusRequestedEvent(proxy)
            }
            .onChange(of: app.focusedEventID) { focusRequestedEvent(proxy) }
        }
    }

    private func row(_ ev: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LineOrStack {
                if let category = ev.category { Chip(text: category) }
                if let subject = ev.subject { Text(subject) }
            } trailing: {
                if let time = ev.time {
                    Text(LibrusDate.minutesOfDay(time).map(LibrusDate.clock) ?? time).monospacedDigit()
                } else if let no = ev.lessonNo {
                    Text("lekcja \(no)")
                }
            }
            .font(.footnote)
            .foregroundStyle(.quiet)
            Text(ev.content.isEmpty ? "(bez opisu)" : ev.content).font(.callout)
            if let teacher = ev.teacher {
                Text(teacher).font(.footnote).foregroundStyle(.quiet)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Spoken.event(ev))
    }

    /// The Pulpit leaves an event id in `AppState`; make sure that entry is visible,
    /// scroll to it and tint it briefly.
    private func focusRequestedEvent(_ proxy: ScrollViewProxy) {
        guard let id = app.focusedEventID else { return }
        app.focusedEventID = nil
        guard let event = repo.events.first(where: { $0.id == id }) else { return }

        search = ""
        if event.isPast { showPast = true }
        highlightedID = id

        Task { @MainActor in
            try? await Task.sleep(for: Self.scrollDelay)
            withAnimation(Theme.Motion.standard) { proxy.scrollTo(id, anchor: .center) }
            try? await Task.sleep(for: Self.highlightDuration)
            guard highlightedID == id else { return }
            withAnimation(Theme.Motion.quick) { highlightedID = nil }
        }
    }
}
