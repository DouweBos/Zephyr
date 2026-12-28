// Ride/RideMinimapCard.swift
// Zephyr
//
// The minimap in the ride's HUD: a glass card with its zoom and a collapse button, the rider's arrow moving four times a
// second; collapsed, one map button. Both choices are remembered.

import SwiftUI
import ZephyrKit

struct RideMinimapCard: View {
    let ride: ZephyrRideSession
    @AppStorage("rideMinimapZoom") private var zoom = MinimapFrame.Zoom.nearby
    @AppStorage("rideMinimapCollapsed") private var collapsed = false

    var body: some View {
        RideMinimapChrome(zoom: $zoom, collapsed: $collapsed) {
            // The ride's distance isn't observed (it moves at 20 Hz), so the map reads it on its own clock.
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                RideMinimap(route: ride.route, distance: ride.distance, zoom: zoom, pack: ride.group.bots.filter(\.isOnRoad).map(\.distance),
                            rivals: ride.rivalDistances,
                            placements: ride.workout?.placements ?? [], junction: ride.freeRide?.nextJunction(),
                            turnRoad: Self.turnRoad(ride.freeRide))
            }
        }
        .onAppear { MinimapBackdrop.warm() }
    }

    /// The first 600 m of the road the chosen turn takes past the next junction.
    static func turnRoad(_ freeRide: FreeRide?) -> [RoadSample] {
        guard let freeRide, let last = freeRide.traversals.last else { return [] }
        let world = WorldMap.aeolia
        return Array(world.samples(world.next(after: last, turn: freeRide.turn)).prefix(60))
    }
}

/// The card round the map: its zoom and collapse buttons, or only a map button while collapsed.
struct RideMinimapChrome<Map: View>: View {
    @Binding var zoom: MinimapFrame.Zoom
    @Binding var collapsed: Bool
    @ViewBuilder let map: () -> Map

    static var side: CGFloat { 220 }

    var body: some View {
        if collapsed {
            GlassIconButton(symbol: "map", label: "Show the map") { withAnimation { collapsed = false } }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(zoom.title.uppercased())
                        .font(.sectionLabel)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    GlassIconButton(symbol: zoom == .nearby ? "arrow.up.left.and.arrow.down.right" : "location.fill",
                                    label: zoom == .nearby ? "Show the whole route" : "Show nearby", size: 30) {
                        zoom = zoom == .nearby ? .route : .nearby
                    }
                    GlassIconButton(symbol: "chevron.up", label: "Hide the map", size: 30) { withAnimation { collapsed = true } }
                }
                map()
                    .frame(width: Self.side, height: Self.side)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            }
            .padding(Theme.Spacing.sm)
            .frame(width: Self.side + Theme.Spacing.sm * 2)
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        }
    }
}

#Preview("Ride minimap card") {
    @Previewable @State var zoom = MinimapFrame.Zoom.nearby
    @Previewable @State var collapsed = false
    let route = RouteLibrary.route(id: "polder-classic")!
    MinimapBackdrop.prepare()
    return RideMinimapChrome(zoom: $zoom, collapsed: $collapsed) {
        RideMinimap(route: route, distance: 3000, zoom: zoom, pack: [2980, 3010, 3040])
    }
    .padding()
    .background(Theme.World.sky)
}

#Preview("Ride minimap, collapsed") {
    RideMinimapChrome(zoom: .constant(.nearby), collapsed: .constant(true)) { EmptyView() }
        .padding()
        .background(Theme.World.sky)
}
