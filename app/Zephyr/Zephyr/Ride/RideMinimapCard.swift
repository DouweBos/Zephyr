// Ride/RideMinimapCard.swift
// Zephyr
//
// The minimap in the ride's HUD: a frosted card with its zoom and a collapse button, the rider's arrow moving four times a
// second and switching islands with the world's camera; collapsed, one map button. Both choices are remembered.

import SwiftUI
import ZephyrKit

struct RideMinimapCard: View {
    let ride: ZephyrRideSession
    @AppStorage("rideMinimapZoom") private var zoom = MinimapFrame.Zoom.nearby
    @AppStorage("rideMinimapCollapsed") private var collapsed = false

    var body: some View {
        RideMinimapChrome(zoom: $zoom, collapsed: $collapsed) {
            // The ride's distance isn't observed (it moves at 20 Hz), so the map reads it on its own clock.
            // The island the world shows is observed, so the map switches through a gate in the frame its camera cuts.
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                // swiftlint:disable:next redundant_discardable_let
                let _ = ride.shownSide
                RideMinimap(route: ride.route, distance: ride.shown?.distance ?? ride.distance, zoom: zoom, pack: ride.packDistances,
                            rivals: ride.rivalDistances,
                            placements: ride.workout?.placements ?? [], junction: ride.freeRide?.nextJunction,
                            turnRoad: Self.turnRoad(ride.freeRide), shown: ride.shown)
            }
        }
        .onAppear { MinimapBackdrop.warm() }
    }

    /// The first 600 m of the road the chosen turn takes past the next junction.
    static func turnRoad(_ freeRide: EngineFreeRide?) -> [RoadSample] {
        freeRide?.turnRoad ?? []
    }
}

/// The card round the map: the map edge to edge in the frost, its zoom and collapse buttons over its top corner, or only
/// a map button while collapsed.
struct RideMinimapChrome<Map: View>: View {
    @Binding var zoom: MinimapFrame.Zoom
    @Binding var collapsed: Bool
    @ViewBuilder let map: () -> Map

    static var side: CGFloat { 240 }

    var body: some View {
        if collapsed {
            GlassIconButton(symbol: "map", label: "Show the map") { withAnimation { collapsed = false } }
        } else {
            map()
                .frame(width: Self.side, height: Self.side)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Text(zoom.title.uppercased())
                        .font(.sectionLabel)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, 3)
                        .background(Theme.surface.opacity(0.8), in: Capsule())
                        .padding(Theme.Spacing.sm)
                }
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: Theme.Spacing.xs) {
                        GlassIconButton(symbol: zoom == .nearby ? "arrow.up.left.and.arrow.down.right" : "location.fill",
                                        label: zoom == .nearby ? "Show the whole route" : "Show nearby", size: 28) {
                            zoom = zoom == .nearby ? .route : .nearby
                        }
                        GlassIconButton(symbol: "chevron.down", label: "Hide the map", size: 28) { withAnimation { collapsed = true } }
                    }
                    .padding(Theme.Spacing.xs)
                }
                .padding(Theme.Spacing.xs)
                .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.card + Theme.Spacing.xs, style: .continuous))
        }
    }
}

#Preview("Ride minimap card") {
    @Previewable @State var zoom = MinimapFrame.Zoom.nearby
    @Previewable @State var collapsed = false
    let route = EngineRoutes.route(id: "polder-classic")!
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
