// Components/UpcomingProfileView.swift
// Zephyr
//
// The road just ahead of the rider, as Zwift's ride profile draws it: the next few kilometres at a readable vertical
// exaggeration, each stretch coloured by its gradient, the rider's dot and the kilometres to come.

import SwiftUI
import ZephyrKit

struct UpcomingProfileView: View {
    let route: Route
    let position: Double
    var placements: [RouteWorkout.Placement] = []
    var height: CGFloat = 84

    /// A little road behind the rider, the next 3 km ahead.
    static let behindM = 300.0
    static let aheadM = 3000.0
    static let stepM = 25.0
    /// The least height the profile spans, so a flat road reads flat rather than its ripples filling the card.
    static let minimumSpanM = 40.0

    var body: some View {
        Canvas { context, size in
            let window = Self.window(at: position, route: route)
            let count = Int((window.upperBound - window.lowerBound) / Self.stepM)
            let heights = (0...count).map { elevation(window.lowerBound + Double($0) * Self.stepM) }
            let span = Self.verticalSpan(heights)
            let low = (heights.min() ?? 0) - (span - ((heights.max() ?? 0) - (heights.min() ?? 0))) * 0.25
            let plot = size.height - 14
            func x(_ distance: Double) -> CGFloat { size.width * CGFloat((distance - window.lowerBound) / (window.upperBound - window.lowerBound)) }
            func y(_ metres: Double) -> CGFloat { plot * (1 - CGFloat((metres - low) / span)) }
            func point(_ k: Int) -> CGPoint { CGPoint(x: x(window.lowerBound + Double(k) * Self.stepM), y: y(heights[k])) }

            // Each 25 m stretch filled in its gradient's colour under the road's line, the road behind the rider faded;
            // the bands overlap a little and are clipped to the ground, so no seams show between them.
            var ground = Path()
            ground.move(to: CGPoint(x: 0, y: plot))
            for k in 0...count { ground.addLine(to: point(k)) }
            ground.addLine(to: CGPoint(x: size.width, y: plot))
            ground.closeSubpath()
            context.drawLayer { layer in
                layer.clip(to: ground)
                for k in 0..<count {
                    let behind = window.lowerBound + Double(k) * Self.stepM < position
                    let colour = Theme.zone(index: Self.band(forGrade: Self.grade(heights, at: k)))
                    let band = CGRect(x: point(k).x, y: 0, width: point(k + 1).x - point(k).x + 0.75, height: plot)
                    layer.fill(Path(band), with: .color(colour.opacity(behind ? 0.3 : 0.85)))
                }
                // A tunnel's stretch shaded over its gradient, the hill standing over the road.
                for span in Self.tunnelSpans(route: route, window: window) {
                    layer.fill(Path(CGRect(x: x(span.lowerBound), y: 0, width: x(span.upperBound) - x(span.lowerBound), height: plot)),
                               with: .color(Theme.textPrimary.opacity(0.45)))
                }
            }
            for placement in placements where placement.isHard {
                let rect = CGRect(x: x(placement.startM), y: plot - 5, width: max(2, x(placement.endM) - x(placement.startM)), height: 5)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Theme.zone(placement.target)))
            }
            var line = Path()
            line.move(to: point(0))
            for k in 1...count { line.addLine(to: point(k)) }
            context.stroke(line, with: .color(Theme.textPrimary), lineWidth: 1.5)
            // The tunnel's roof, dashed over the road through it.
            for span in Self.tunnelSpans(route: route, window: window) {
                var roof = Path()
                for d in stride(from: span.lowerBound, through: span.upperBound, by: Self.stepM / 2) {
                    let p = CGPoint(x: x(d), y: y(elevation(d)) - 7)
                    if roof.isEmpty { roof.move(to: p) } else { roof.addLine(to: p) }
                }
                context.stroke(roof, with: .color(Theme.textPrimary), style: StrokeStyle(lineWidth: 2, lineCap: .butt, dash: [4, 3]))
            }

            let rider = CGPoint(x: x(position), y: y(elevation(position)))
            let dot = Path(ellipseIn: CGRect(x: rider.x - 5, y: rider.y - 5, width: 10, height: 10))
            context.fill(dot, with: .color(Theme.accent))
            context.stroke(dot, with: .color(Theme.textPrimary), lineWidth: 1.5)
            for km in 1...Int(Self.aheadM / 1000) {
                // The last mark sits at the card's edge, so it's set flush right rather than cut in half.
                let last = km == Int(Self.aheadM / 1000)
                context.draw(Text("\(km) km").font(.monoCaption).foregroundStyle(Theme.textSecondary),
                             at: CGPoint(x: min(x(position + Double(km) * 1000), size.width), y: size.height),
                             anchor: last ? .bottomTrailing : .bottom)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let ahead = stride(from: position, through: position + Self.aheadM, by: Self.stepM).map(elevation)
        let climb = zip(ahead, ahead.dropFirst()).reduce(0) { $0 + max(0, $1.1 - $1.0) }
        let steepest = (0..<max(1, ahead.count - 1)).map { Self.grade(ahead, at: $0) }.max() ?? 0
        let km = Int(Self.aheadM / 1000), percent = Int((steepest * 100).rounded())
        let text = "Profile ahead: \(Int(climb)) metres of climbing in the next \(km) km, steepest \(percent)%"
        guard let next = Self.tunnelSpans(route: route, window: position...(position + Self.aheadM)).first else { return text }
        return text + (next.lowerBound <= position ? ", in a tunnel" : ", a tunnel in \(Format.km(next.lowerBound - position))")
    }

    /// The tunnels inside `window`, clipped to it, in the window's metres (on a loop, the next lap's too).
    static func tunnelSpans(route: Route, window: ClosedRange<Double>) -> [ClosedRange<Double>] {
        let length = route.lengthM
        guard length > 0, !route.tunnels.isEmpty else { return [] }
        let laps = route.isLoop ? Int((window.lowerBound / length).rounded(.down)) - 1...Int((window.upperBound / length).rounded(.down)) + 1 : 0...0
        return laps.flatMap { lap in
            route.tunnels.compactMap { t -> ClosedRange<Double>? in
                let a = max(window.lowerBound, t.startM + Double(lap) * length), b = min(window.upperBound, t.endM + Double(lap) * length)
                return a < b ? a...b : nil
            }
        }.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Route elevation, past the end of a loop onto its next lap.
    private func elevation(_ distance: Double) -> Double {
        let length = route.lengthM
        guard length > 0 else { return 0 }
        let wrapped = route.isLoop ? distance.truncatingRemainder(dividingBy: length) : min(max(distance, 0), length)
        return route.profileElevation(at: wrapped < 0 ? wrapped + length : wrapped)
    }

    /// Metres from the start the profile spans: from a little behind the rider to the road ahead, never before a
    /// point-to-point route's start.
    static func window(at position: Double, route: Route) -> ClosedRange<Double> {
        let start = route.isLoop ? position - behindM : max(0, position - behindM)
        return start...(start + behindM + aheadM)
    }

    /// Height the profile spans: the road's own rise and fall with a little headroom, at least `minimumSpanM`.
    static func verticalSpan(_ heights: [Double]) -> Double {
        let rise = (heights.max() ?? 0) - (heights.min() ?? 0)
        return max(rise * 1.15, minimumSpanM)
    }

    /// Gradient over 100 m centred on stretch `k`, so a single noisy sample doesn't flicker its colour.
    static func grade(_ heights: [Double], at k: Int) -> Double {
        guard heights.count > 1 else { return 0 }
        let a = max(0, k - 1), b = min(heights.count - 1, k + 3)
        return (heights[b] - heights[a]) / (Double(b - a) * stepM)
    }

    /// Zone colour for a gradient, Zwift-style: downhill blue, under 3% green, then yellow, orange, red, and purple
    /// from 12%.
    static func band(forGrade grade: Double) -> Int {
        switch grade {
        case ..<(-0.01): 2
        case ..<0.03: 3
        case ..<0.06: 4
        case ..<0.09: 5
        case ..<0.12: 6
        default: 7
        }
    }
}

#Preview("Upcoming profile") {
    VStack(spacing: Theme.Spacing.lg) {
        ForEach(["alpe-dhuez", "polder-loop", "koppenberg"], id: \.self) { id in
            if let route = EngineRoutes.route(id: id) {
                VStack(alignment: .leading) {
                    Text(route.name).font(.rowTitle)
                    UpcomingProfileView(route: route, position: route.lengthM * 0.4)
                }
                .frame(width: 520)
                .card()
            }
        }
    }
    .padding()
    .background(Theme.background)
}

#Preview("Profile through a tunnel") {
    // A climb with a tunnel put on it ahead of the rider, as a design with one hands over.
    VStack(alignment: .leading) {
        if let route = EngineRoutes.route(id: "alpe-dhuez").map(previewTunnel) {
            Text(route.name).font(.rowTitle)
            UpcomingProfileView(route: route, position: route.lengthM * 0.4)
        }
    }
    .frame(width: 520)
    .card()
    .padding()
    .background(Theme.background)
}

private func previewTunnel(_ route: Route) -> Route {
    var route = route
    let position = route.lengthM * 0.4
    route.tunnels = [TunnelStretch(startM: position + 600, endM: position + 1700, name: "Ridgeway Tunnel")]
    return route
}
