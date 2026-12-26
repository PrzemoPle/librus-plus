import WidgetKit
import SwiftUI

@main
struct MojLibrusWidgetBundle: WidgetBundle {
    var body: some Widget {
        ChildTimetableWidget()
        TimetableWidget()
    }
}
