import SwiftUI

/// Stays above every screen of the preview, so nobody takes the made-up children for
/// real ones, and always offers the way back to logging in.
struct DemoBar: View {
    @Environment(AppState.self) private var app

    var body: some View {
        LineOrStack {
            Text("Przykładowe dane")
                .font(.subheadline)
                .foregroundStyle(.quiet)
        } trailing: {
            Button("Zakończ podgląd") {
                Haptics.tap()
                app.closeDemo()
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, Theme.Space.sm)
        .background(Color.appSurface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Divider() }
    }
}
