import AppIntents
import SwiftUI
import WidgetKit

/// The plan of one child, picked in the widget's own settings.
struct ChildTimetableWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "DzienniczekChildTimetable", intent: ChooseChildIntent.self,
                               provider: ChildProvider()) { entry in
            PlanWidgetView(moment: entry.moment)
        }
        .configurationDisplayName("Plan wybranego dziecka")
        .description("Dziecko wybierasz w ustawieniach widżetu. Działa też na ekranie blokady.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct ChildProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlanEntry { .sample }

    func snapshot(for configuration: ChooseChildIntent, in context: Context) async -> PlanEntry {
        context.isPreview ? .preview(configuration.child?.id) : .current(configuration.child?.id)
    }

    func timeline(for configuration: ChooseChildIntent, in context: Context) async -> Timeline<PlanEntry> {
        PlanEntry.timeline(configuration.child?.id)
    }
}

struct ChooseChildIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Plan wybranego dziecka"
    static let description = IntentDescription("Wybierz, czyje lekcje pokazuje widżet.")

    /// Empty until picked: then the widget follows the app.
    @Parameter(title: "Dziecko")
    var child: ChildEntity?
}

struct ChildEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dziecko"
    static let defaultQuery = ChildQuery()

    /// Synergia login.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ChildQuery: EntityQuery {
    /// A child who is not linked right now (after logging out) is still an answer:
    /// without one the widget would quietly go over to showing another child.
    func entities(for identifiers: [String]) async throws -> [ChildEntity] {
        let feed = SharedStore.load()
        return identifiers.map { ChildEntity(id: $0, name: feed.child($0)?.name ?? "Niepołączone dziecko") }
    }

    func suggestedEntities() async throws -> [ChildEntity] {
        SharedStore.load().children.filter { !$0.login.isEmpty }.map { ChildEntity(id: $0.login, name: $0.name) }
    }
}
