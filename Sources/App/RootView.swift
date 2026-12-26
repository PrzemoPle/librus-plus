import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(TabLayout.self) private var layout
    @Environment(\.scenePhase) private var scenePhase
    private let tapped = TappedNotification.shared

    var body: some View {
        ZStack {
            switch app.phase {
            case .loading:
                LaunchView()
                    .transition(.opacity)
            case .loggedOut:
                LoginView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .loggedIn:
                if let repo = app.repository {
                    if app.isDemo {
                        VStack(spacing: 0) {
                            DemoBar()
                            ZStack { tabs(of: repo) }
                        }
                    } else {
                        tabs(of: repo)
                    }
                } else {
                    LaunchView()
                }
            }
        }
        #if DEBUG
        .overlay { if let page = WidgetGallery.Page.asked { WidgetGallery(page: page) } }
        #endif
        .animation(Theme.Motion.emphasized, value: app.phase)
        .animation(Theme.Motion.standard, value: app.repository?.account.login)
        .task {
            if case .loading = app.phase { await app.bootstrap() }
            #if DEBUG
            await app.openDemoIfAsked(bar: layout)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            // Returning to the foreground (incl. from the app switcher) — refresh.
            guard phase == .active, case .loggedIn = app.phase else { return }
            app.normalizeTimetableWeek()
            Task { await app.refreshFamily(onlyStale: true) }
        }
        // A widget leads to a child's plan the same way a notification does.
        .onOpenURL { url in
            if let route = NotificationRoute(url: url) { tapped.route = route }
        }
        .onChange(of: tapped.route, initial: true) { openTappedNotification() }
        .onChange(of: app.phase) { openTappedNotification() }
    }

    /// Keyed on the child: switching rebuilds the tabs with fresh navigation, so no
    /// detail view of the other child lingers.
    private func tabs(of repo: DataRepository) -> some View {
        MainTabView()
            .environment(repo)
            .id("\(repo.account.login)#\(app.navigationEpoch)")
            .transition(switchTransition)
    }

    /// Before the login is known the notification waits for the next phase.
    private func openTappedNotification() {
        guard case .loggedIn = app.phase, let route = tapped.route else { return }
        tapped.route = nil
        let isInBar = layout.contains(route.target.tab)
        Task { await app.open(route, isInBar: isInBar) }
    }

    /// A swipe between children slides the tabs the way the finger moved; a pick
    /// from the menu cross-fades.
    private var switchTransition: AnyTransition {
        switch app.lastSwitch {
        case .menu:
            return .opacity
        case .forward:
            return .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
        case .backward:
            return .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing))
        }
    }
}

private struct LaunchView: View {
    var body: some View {
        VStack(spacing: Theme.Space.lg) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }
}
