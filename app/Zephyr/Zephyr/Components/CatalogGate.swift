// Components/CatalogGate.swift
// Zephyr
//
// Shows its content once the workout catalog is loaded; a loading or offline state before that.

import SwiftUI
import ZephyrKit

struct CatalogGate<Content: View>: View {
    @Environment(AppSession.self) private var app
    @ViewBuilder var content: () -> Content

    var body: some View {
        switch app.catalog.phase {
        case .ready:
            content()
        case .loading:
            ProgressView("Loading workouts")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable:
            EmptyStateView(systemImage: "wifi.slash", title: "Workouts need a connection the first time",
                           subtitle: "Zephyr keeps them on this device once they've loaded.",
                           actionTitle: "Try again") {
                Task { await app.catalog.refresh() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#Preview("Catalog gate") {
    CatalogGate { Text("Catalog ready") }
        .environment(AppSession.preview())
}
