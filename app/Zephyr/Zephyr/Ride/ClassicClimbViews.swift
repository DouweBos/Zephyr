// Ride/ClassicClimbViews.swift
// Zephyr
//
// The classic climbs: a card per climb in the route picker with its published figures, and a card on its detail
// comparing those with Zephyr's road, its steady stretches for intervals, and where the data comes from.

import SwiftUI
import ZephyrKit

/// A classic climb in the route picker as the server lists it: the climb's real figures, not the hill-repeat route's.
struct ClassicClimbCard: View {
    let route: Route
    let climb: WorldClimb
    /// The route's badge, sealed on the card once earned.
    var badge: RouteBadge?

    var body: some View {
        let stats = climb
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label("\(climb.side), \(climb.country)", systemImage: RouteStyle.classic.symbol)
                    .font(.sectionLabel)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Label("Gate on Summit Isle", systemImage: "door.left.hand.open")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack {
                Text(climb.name).font(.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                RouteBadgeSeal(badge: badge)
            }
            ElevationProfileView(route: route, height: 56)
            SurfaceStripView(route: route, height: 4)
            HStack(spacing: Theme.Spacing.lg) {
                Label(String(format: "%.1f km", stats.lengthKm), systemImage: "arrow.left.and.right")
                Label("\(Int(stats.gainM)) m", systemImage: "arrow.up.right")
                Label(String(format: "%.1f%% avg", stats.averagePct), systemImage: "chart.line.uptrend.xyaxis")
                Label(String(format: "%.0f%% max", stats.maxPct), systemImage: "triangle")
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// On a classic climb's detail: real against ridden figures, the steady stretches, and the data's sources.
struct ClassicClimbDetailCard: View {
    let route: Route
    let island: ClimbIsland

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("The climb").font(.headline).foregroundStyle(Theme.textPrimary)
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.lg, verticalSpacing: Theme.Spacing.xs) {
                GridRow {
                    Text("")
                    ForEach(["Length", "Climbing", "Average", "Steepest"], id: \.self) {
                        Text($0.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    }
                }
                row("Published", island.climb.published)
                row("In Zephyr", island.climb.simulated)
            }
            if !steady.isEmpty {
                Text("Steady stretches").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                ForEach(steady) { steady in
                    HStack {
                        Text("at \(Format.km(steady.startM))").font(.caption).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("\(Format.km(steady.lengthM)) · \(String(format: "%.1f%%", steady.averageGrade * 100))")
                            .font(.monoCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(Self.trainingNote)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let source = island.climb.published.source {
                Text("Published figures: \(source).").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            ForEach(island.climb.attribution, id: \.self) { line in
                Text(line).font(.caption2).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
    }

    static let trainingNote = "A threshold or sweet-spot workout matched here puts its intervals on these stretches; "
        + "in ERG the trainer holds the workout's power, not the gradient."

    /// The steady stretches on the way up, not the way home through the gates.
    private var steady: [Climb] {
        let top = route.points.max { $0.elevationM < $1.elevationM }?.distanceM ?? route.lengthM
        return route.steadySections.filter { $0.startM < top }
    }

    private var summary: String {
        "\(island.climb.name) \(island.climb.side), on its real road and gradients, on an island of its own: ride through "
            + "its gate on Summit Isle to the foot, and through the return gate past the top back to the plaza."
    }

    private func row(_ title: String, _ stats: ClimbStats) -> some View {
        GridRow {
            Text(title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
            Text(String(format: "%.1f km", stats.lengthKm))
            Text("\(Int(stats.gainM)) m")
            Text(String(format: "%.1f%%", stats.averagePct))
            Text(String(format: "%.1f%%", stats.maxPct))
        }
        .font(.monoCaption)
        .foregroundStyle(Theme.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Classic climb card") {
    let route = EngineRoutes.route(id: "alpe-dhuez")!
    ClassicClimbCard(route: route, climb: .preview,
                     badge: RouteBadge(id: route.id, name: route.name, isClassicClimb: true, completions: [.now]))
        .padding()
        .frame(width: 360)
        .background(Theme.background)
}

#Preview("Classic climb detail") {
    let route = EngineRoutes.route(id: "ventoux-bedoin")!
    ScrollView {
        ClassicClimbDetailCard(route: route, island: ClimbRoutes.island(for: route)!).padding()
    }
    .frame(width: 760, height: 620)
    .background(Theme.background)
}
