// Components/RoadSurfaceViews.swift
// Zephyr
//
// A route's road surfaces: a strip under its profile where it leaves asphalt, chips with how much of each, the named
// sectors, and the chip that names the surface when the rider rolls onto a new one.

import SwiftUI
import ZephyrKit

extension RoadSurface {
    /// The world palette's colour for the surface, so the strip matches the road on screen.
    var color: Color {
        switch self {
        case .asphalt: Theme.subtleFill
        case .worn: Theme.World.paint(.road)
        case .cobbles: Theme.World.paint(.rock)
        case .gravel, .hardpack, .sand: Theme.World.paint(.sand)
        case .chunky: Theme.World.paint(.rock)
        case .forest: Theme.World.paint(.dirt)
        case .bricks: Theme.World.paint(.brick)
        case .boardwalk: Theme.World.paint(.dirt)
        case .concrete: Theme.World.paint(.roadLine)
        }
    }
}

/// Where the route leaves asphalt, laid along the same distance as the profile above it.
struct SurfaceStripView: View {
    let route: Route
    var range: ClosedRange<Double>?
    var height: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let window = range ?? 0...route.lengthM
            let span = window.upperBound - window.lowerBound
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 2), with: .color(Theme.subtleFill))
            // A window past the loop's end wraps onto its start.
            let laps = route.isLoop ? [0.0, route.lengthM, 2 * route.lengthM] : [0.0]
            for lap in laps {
                for stretch in route.surfaces where stretch.surface != .asphalt {
                    let start = stretch.startM + lap - window.lowerBound, end = stretch.endM + lap - window.lowerBound
                    guard end > 0, start < span else { continue }
                    let rect = CGRect(x: size.width * max(0, start / span), y: 0,
                                      width: max(1.5, size.width * (min(span, end) - max(0, start)) / span), height: size.height)
                    context.fill(Path(rect), with: .color(stretch.surface.color))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// How much of the route is cobbles, gravel and the rest, roughest first.
struct SurfaceSharesView: View {
    let route: Route

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(route.surfaceShares, id: \.surface) { share in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(share.surface.color).frame(width: 10, height: 10)
                    Text("\(share.surface.title) \(Format.km(share.metres))")
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(share.surface.title), \(Format.km(share.metres))")
            }
        }
        .font(.monoCaption)
        .foregroundStyle(Theme.textSecondary)
    }
}

/// The surface under the rider, shown for a few seconds after it changes: "Cobbles · Cobbler's Wall".
struct SurfaceChip: View {
    let stretch: SurfaceStretch

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: stretch.surface.symbol).foregroundStyle(stretch.surface.color).accessibilityHidden(true)
            Text(stretch.surface.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
            if let name = stretch.name {
                Text(name).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .glass(in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Surface: \(stretch.surface.title)\(stretch.name.map { ", \($0)" } ?? "")")
    }
}

#Preview("Surface strip and shares") {
    let route = EngineRoutes.route(id: "polder-classic") ?? EngineRoutes.all[0]
    return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
        ElevationProfileView(route: route, height: 120)
        SurfaceStripView(route: route)
        SurfaceSharesView(route: route)
    }
    .padding()
    .frame(width: 600)
}

#Preview("Surface chip") {
    VStack(spacing: Theme.Spacing.md) {
        SurfaceChip(stretch: SurfaceStretch(startM: 0, endM: 800, surface: .cobbles, name: "Cobbler's Wall"))
        SurfaceChip(stretch: SurfaceStretch(startM: 0, endM: 800, surface: .gravel))
    }
    .padding()
    .background(Theme.background)
}
