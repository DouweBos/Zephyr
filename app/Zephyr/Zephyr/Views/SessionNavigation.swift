// Views/SessionNavigation.swift
// Zephyr
//
// Opening a session from any tab: the tab that's showing pushes its detail.

import SwiftUI

private struct SessionDestination: ViewModifier {
    @Environment(AppSession.self) private var app
    let tab: AppTab
    let namespace: Namespace.ID
    /// False while the detail shows beside the list (Plan on a wide iPad) rather than pushing.
    let pushes: Bool

    func body(content: Content) -> some View {
        content.navigationDestination(item: Binding(
            get: { pushes && app.selectedTab == tab ? app.openSessionID.map(SessionRoute.init) : nil },
            set: { if pushes { app.openSession($0?.id) } }
        )) { route in
            SessionDetailView(sessionID: route.id)
                .zoomDestination(route.id, in: namespace)
        }
    }
}

struct SessionRoute: Identifiable, Hashable {
    let id: String
}

extension View {
    func sessionDestination(for tab: AppTab, namespace: Namespace.ID, pushes: Bool = true) -> some View {
        modifier(SessionDestination(tab: tab, namespace: namespace, pushes: pushes))
    }
}
