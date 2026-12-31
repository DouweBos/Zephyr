// Ride/ZephyrRideView.swift
// Zephyr
//
// Zephyr Ride's home: the lobby (ride with a pacer, free ride a route or start a workout), the loading card while a
// route is measured, and the ride, which takes over the window.

import SwiftUI
import ZephyrKit

struct ZephyrRideView: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        if let ride = app.zephyrRide {
            RideScreen(ride: ride)
        } else if let starting = app.zephyrRideStarting {
            LoadingWorldCard(load: .starting, title: starting.title, startsWhenReady: starting.armed, start: app.armZephyrRideStart,
                             close: app.cancelZephyrRideStart)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.World.cover)
        } else {
            NavigationStack { LobbyView() }
        }
    }
}

/// The route picker's filter: All, each style, then the Gravel and Cobbles surfaces.
struct RouteFilterChips: View {
    @Binding var filter: RouteFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                button(.all)
                ForEach(RouteStyle.allCases) { button(.style($0)) }
                Divider().frame(height: 18)
                ForEach(RouteFilter.surfaces) { button(.surface($0)) }
            }
        }
    }

    private func button(_ value: RouteFilter) -> some View {
        let selected = filter == value
        return Button { filter = value } label: {
            Text(value.title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.style == nil && value != .all ? "\(value.title) routes" : value.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview("Route filter chips") {
    @Previewable @State var filter = RouteFilter.surface(.gravel)
    RouteFilterChips(filter: $filter).padding().background(Theme.background)
}
