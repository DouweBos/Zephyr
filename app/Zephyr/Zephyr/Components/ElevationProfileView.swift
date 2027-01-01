// Components/ElevationProfileView.swift
// Zephyr
//
// A route's height over distance: climbs shaded, a workout's intervals drawn where they'll fall, the rider's position.

import SwiftUI
import ZephyrKit

struct ElevationProfileView: View {
    let route: Route
    /// The stretch to show, in metres from the start; the whole loop by default.
    var range: ClosedRange<Double>?
    var placements: [RouteWorkout.Placement] = []
    var position: Double?
    var height: CGFloat = 80
    var showsClimbs = true

    private var window: ClosedRange<Double> { range ?? 0...route.lengthM }

    var body: some View {
        Canvas { context, size in
            let samples = 160
            let span = window.upperBound - window.lowerBound
            let heights = (0...samples).map { route.profileElevation(at: window.lowerBound + span * Double($0) / Double(samples)) }
            let low = (heights.min() ?? 0) - 5, high = max((heights.max() ?? 1) + 5, low + 60)
            func point(_ k: Int) -> CGPoint {
                CGPoint(x: size.width * CGFloat(k) / CGFloat(samples),
                        y: size.height * (1 - CGFloat((heights[k] - low) / (high - low))))
            }
            func x(_ distance: Double) -> CGFloat { size.width * CGFloat((distance - window.lowerBound) / span) }

            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            for k in 0...samples { area.addLine(to: point(k)) }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(Theme.subtleFill))

            if showsClimbs {
                for climb in route.climbs where climb.endM > window.lowerBound && climb.startM < window.upperBound {
                    let rect = CGRect(x: x(climb.startM), y: 0, width: x(climb.endM) - x(climb.startM), height: size.height)
                    context.drawLayer { layer in
                        layer.clip(to: area)
                        layer.fill(Path(rect), with: .color(Theme.warning.opacity(0.28)))
                    }
                }
            }
            for placement in placements where placement.isHard {
                let rect = CGRect(x: x(placement.startM), y: size.height - 6,
                                  width: max(2, x(placement.endM) - x(placement.startM)), height: 6)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Theme.zone(placement.target)))
            }
            var line = Path()
            line.move(to: point(0))
            for k in 1...samples { line.addLine(to: point(k)) }
            context.stroke(line, with: .color(Theme.textSecondary), lineWidth: 1.5)

            if let position, window.contains(position) {
                let px = x(position)
                let py = size.height * (1 - CGFloat((route.profileElevation(at: position) - low) / (high - low)))
                context.fill(Path(ellipseIn: CGRect(x: px - 5, y: py - 5, width: 10, height: 10)), with: .color(Theme.accent))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Elevation profile, \(Int(route.gainM)) metres of climbing over \(Format.km(route.lengthM))")
    }
}

extension Format {
    static func km(_ metres: Double) -> String { String(format: metres < 10_000 ? "%.1f km" : "%.0f km", metres / 1000) }
}

#Preview("Elevation profile") {
    VStack(spacing: Theme.Spacing.lg) {
        ForEach(RouteStyle.allCases) { style in
            if let route = EngineRoutes.all.first(where: { $0.style == style }) {
                VStack(alignment: .leading) {
                    Text(route.name).font(.rowTitle)
                    ElevationProfileView(route: route, position: route.lengthM * 0.3)
                }
                .card()
            }
        }
    }
    .padding()
    .background(Theme.background)
}
