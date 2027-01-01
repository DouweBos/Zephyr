// Components/RideMinimap.swift
// Zephyr
//
// The ride's minimap, north up: the island's land and roads, the route with its climbs, segments and the workout's hard
// intervals, the pack and you; nearby round the rider or the whole route.

import SwiftUI
import ZephyrKit

/// Where the minimap looks and how far it sees: world metres (x east, y north) to points in the view.
struct MinimapFrame: Equatable {
    enum Zoom: String, CaseIterable {
        case nearby, route

        var title: String { self == .nearby ? "Nearby" : "Route" }
    }

    let centerX: Double
    let centerY: Double
    let metresPerPoint: Double
    let size: CGSize

    /// Nearby spans this many metres across the map's width.
    static let nearbySpanM = 1500.0

    static func nearby(x: Double, y: Double, size: CGSize, spanM: Double = nearbySpanM) -> MinimapFrame {
        MinimapFrame(centerX: x, centerY: y, metresPerPoint: spanM / max(1, size.width), size: size)
    }

    /// Nearby in `style`: centred halfway between the rider (`here`, as the world drew them, else where `distance`
    /// is) and the road `lookAheadM` on, never past the next gate, so more of what's coming shows than of what's been
    /// ridden. A style with its own scale widens past its span on a big card, looking as far ahead for its width.
    static func nearby(route: Route, distance: Double, style: RideMinimap.Style, size: CGSize, here shown: RoutePosition? = nil)
        -> MinimapFrame {
        let here = shown ?? route.position(at: distance), span = style.spanM(width: size.width)
        guard style.lookAheadM > 0 else { return nearby(x: here.x, y: here.y, size: size, spanM: span) }
        var reach = distance + style.lookAheadM * span / style.nearbySpanM
        if let gate = route.portalsM.map({ $0 + Double(Int(distance / max(1, route.lengthM))) * route.lengthM })
            .first(where: { $0 > distance && $0 < reach }) { reach = gate }
        let ahead = route.position(at: route.isLoop ? reach : min(route.lengthM, reach))
        return nearby(x: (here.x + ahead.x) / 2, y: (here.y + ahead.y) / 2, size: size, spanM: span)
    }

    /// The whole route with a margin round it; through gates, the island you're riding on (`side`, the gates passed).
    static func route(_ route: Route, size: CGSize, side: Int = 0, margin: Double = 0.1) -> MinimapFrame {
        let piece = route.piece(side: side)
        let xs = piece.map(\.x), ys = piece.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        let span = max((maxX - minX) / max(1, size.width), (maxY - minY) / max(1, size.height), 0.5)
        return MinimapFrame(centerX: (minX + maxX) / 2, centerY: (minY + maxY) / 2, metresPerPoint: span * (1 + 2 * margin),
                            size: size)
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: size.width / 2 + (x - centerX) / metresPerPoint, y: size.height / 2 - (y - centerY) / metresPerPoint)
    }

    /// World paths into the view: y flips, since the view's y runs down.
    var transform: CGAffineTransform {
        CGAffineTransform(a: 1 / metresPerPoint, b: 0, c: 0, d: -1 / metresPerPoint,
                          tx: size.width / 2 - centerX / metresPerPoint, ty: size.height / 2 + centerY / metresPerPoint)
    }

    func contains(_ point: CGPoint, inset: CGFloat = 0) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset).contains(point)
    }
}

/// The map itself, drawn from values so previews and snapshots can hold it still.
struct RideMinimap: View {
    let route: Route
    /// Metres ridden along the route, laps included.
    let distance: Double
    var zoom = MinimapFrame.Zoom.nearby
    var pack: [Double] = []
    /// Your race rivals among the pack, drawn larger in the accent.
    var rivals: [Double] = []
    var placements: [RouteWorkout.Placement] = []
    /// Riding free: the junction ahead and the road the chosen turn takes past it.
    var junction: Junction?
    var turnRoad: [RoadSample] = []
    /// An event's arches, their lines and a race's pen, drawn where Zephyr World stands them.
    var course: EventCourseLayout?
    var style = Style.hud
    /// You as the world's last frame drew you: the map shows the island that frame did, switching as its camera cuts.
    var shown: RideShown?

    /// How far Nearby sees and what it marks: the HUD's tight view round the rider, the companion's wider one up the
    /// road with the climbs and segments named, on a phone held at arm's length, or the flat view's, as wide as its card.
    struct Style: Equatable {
        var nearbySpanM: Double
        var lookAheadM: Double
        /// Rings of 1 km tiles round the view's centre: 1 is the 3×3.
        var tileRing: Int
        var marksAhead: Bool
        /// Nearby holds this scale on a card wider than its span, rather than stretching the span over it.
        var metresPerPoint: Double?
        /// The ground's tiles painted at the scale drawn, at both zooms, so a big card stays sharp.
        var sharpGround = false
        var labelFont = Font.caption2
        /// The HUD's clean map: the islands' shape in white over a pale sea with inland water, no biomes, dark marks.
        var clean = false

        static let hud = Style(nearbySpanM: hudNearbySpanM, lookAheadM: 0, tileRing: 2, marksAhead: false, clean: true)
        /// Wider than the painted Nearby, so the roads round you read as a map rather than one line.
        static let hudNearbySpanM = 2500.0
        static let companion = Style(nearbySpanM: 3_500, lookAheadM: 1_400, tileRing: 2, marksAhead: true)
        static let flat = Style(nearbySpanM: 3_500, lookAheadM: 1_400, tileRing: 2, marksAhead: true, metresPerPoint: 2.5,
                                sharpGround: true, labelFont: .callout)

        func spanM(width: CGFloat) -> Double { max(nearbySpanM, (metresPerPoint ?? 0) * width) }
    }

    func mapFrame(in size: CGSize) -> MinimapFrame {
        zoom == .nearby ? .nearby(route: route, distance: distance, style: style, size: size, here: shown.map(Self.position))
            : .route(route, size: size, side: shown?.side ?? route.side(at: distance))
    }

    private static func position(_ shown: RideShown) -> RoutePosition {
        RoutePosition(x: shown.x, y: shown.y, elevationM: 0, heading: shown.heading)
    }

    /// Where the arrow goes: where the world drew you, else where the route is at `distance`.
    private var here: RoutePosition { shown.map(Self.position) ?? route.position(at: distance) }

    /// The ground tiles a frame draws: those it covers at its own scale with sharp ground, else Nearby's round its centre.
    func groundTiles(for frame: MinimapFrame) -> [MinimapTiles.Key] {
        if style.clean {
            let keys = zoom == .nearby ? MinimapTiles.around(x: frame.centerX, y: frame.centerY, ring: style.tileRing) : []
            return keys.map { MinimapTiles.Key(x: $0.x, y: $0.y, clean: true) }
        }
        if style.sharpGround { return MinimapTiles.covering(frame, metresPerPixel: MinimapTiles.scale(for: frame)) }
        return zoom == .nearby ? MinimapTiles.around(x: frame.centerX, y: frame.centerY, ring: style.tileRing) : []
    }

    /// Paints the ground for a map of this size now, for previews and snapshots that draw a single frame.
    func prepareGround(size: CGSize) {
        MinimapTiles.prepare(groundTiles(for: mapFrame(in: size)))
    }

    var body: some View {
        // Read as the body runs, so the map redraws as its ground lands even while nothing it shows has moved: the
        // tiles and backdrop paint off the main actor, and a rider standing in a pen never moves the map to pick them up.
        let ground = MinimapTiles.revision.count
        Canvas { context, size in
            _ = ground
            draw(in: &context, frame: mapFrame(in: size), here: here)
        }
        // Neutral until the land and sea are painted, rather than all sea; the clean map lets its panel show.
        .background(style.clean ? .clear : Theme.surfaceRaised)
        .onAppear { MinimapBackdrop.warm() }
        .accessibilityElement()
        .accessibilityLabel("Map")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        var parts = [zoom == .nearby ? "Nearby" : "Whole route"]
        if let junction {
            parts.append("\(Format.km(max(0, route.lengthM - distance))) to \(junction.name)")
        } else if route.isLoop, route.lengthM > 0 {
            parts.append("\(Int(route.wrap(distance) / route.lengthM * 100))% of the lap ridden")
        }
        if let next = placements.first(where: { $0.isHard && $0.endM > distance }), next.startM > distance {
            parts.append("next hard interval in \(Format.km(next.startM - distance))")
        }
        return parts.joined(separator: ", ")
    }

    /// The island under everything: land and sea, Nearby's sharp tiles round you, and the towns.
    private func drawLand(in context: inout GraphicsContext, frame: MinimapFrame, here: RoutePosition) {
        if style.clean {
            drawShape(in: &context, frame: frame)
            drawTiles(in: &context, frame: frame)
            return
        }
        if let backdrop = MinimapBackdrop.image {
            // Past every island there's only open sea, never the empty background.
            context.fill(Path(CGRect(origin: .zero, size: frame.size)), with: .color(Theme.World.paint(.water)))
            let extent = MinimapBackdrop.extent
            let topLeft = frame.point(extent.minX, extent.maxY), bottomRight = frame.point(extent.maxX, extent.minY)
            context.draw(Image(decorative: backdrop, scale: 1).interpolation(.medium),
                         in: CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y))
        }
        drawTiles(in: &context, frame: frame)
        for town in MinimapPaths.towns {
            let p = frame.point(town.x, town.y), r = max(3, town.radiusM / frame.metresPerPoint)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(Theme.World.roof.opacity(0.45)))
        }
    }

    /// The kilometre tiles over the backdrop, finer: Nearby's at 5 m a pixel, or at the card's scale.
    private func drawTiles(in context: inout GraphicsContext, frame: MinimapFrame) {
        for (key, image) in MinimapTiles.tiles(groundTiles(for: frame)) {
            let topLeft = frame.point(key.minX, key.maxY), side = MinimapTiles.sizeM / frame.metresPerPoint
            context.draw(Image(decorative: image, scale: 1).interpolation(.high),
                         in: CGRect(x: topLeft.x, y: topLeft.y, width: side, height: side))
        }
    }

    /// The clean map's ground: a pale sea and the islands' shape over it.
    private func drawShape(in context: inout GraphicsContext, frame: MinimapFrame) {
        // Opaque, as the clean tiles' pale water is, so the two meet without a seam.
        let all = Path(CGRect(origin: .zero, size: frame.size))
        context.fill(all, with: .color(Theme.World.signWhite))
        context.fill(all, with: .color(Theme.World.paint(.water).opacity(0.3)))
        guard let shape = MinimapBackdrop.shape else { return }
        let extent = MinimapBackdrop.extent
        let topLeft = frame.point(extent.minX, extent.maxY), bottomRight = frame.point(extent.maxX, extent.minY)
        context.draw(Image(decorative: shape, scale: 1).interpolation(.high),
                     in: CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y))
    }

    /// The marks' ink: white over the painted map, dark over the clean one.
    private var ink: Color { style.clean ? Theme.textPrimary : Theme.World.signWhite }
    private var outline: Color { style.clean ? Theme.surface : Theme.World.tyre }

    private func draw(in context: inout GraphicsContext, frame: MinimapFrame, here: RoutePosition) {
        let transform = frame.transform
        drawLand(in: &context, frame: frame, here: here)
        let thin = zoom == .nearby ? (style.clean ? 3 : 2.5) : 1.2
        let roads = style.clean ? Theme.textSecondary.opacity(0.45) : Theme.World.paint(.roadLine).opacity(0.7)
        context.stroke(MinimapPaths.roads.applying(transform), with: .color(roads),
                       style: StrokeStyle(lineWidth: thin, lineCap: .round, lineJoin: .round))
        let line = zoom == .nearby ? 5.0 : 3.0
        // Climbs glow under the route, so the intervals drawn over it keep their own colours.
        for climb in route.climbs {
            stroke(range: climb.startM...climb.endM, color: Theme.warning.opacity(0.55), width: line + 6, in: &context,
                   transform: transform)
        }
        context.stroke(MinimapPaths.route(route).applying(transform), with: .color(Theme.accent),
                       style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        // Under a hill the road and route break into dashes.
        context.stroke(MinimapPaths.tunnels.applying(transform), with: .color(outline),
                       style: StrokeStyle(lineWidth: line + 1, lineCap: .butt, dash: [3, 3]))
        // Hard intervals over the route where they'll fall, in their zone's colour.
        if style.marksAhead {
            for segment in route.segments {
                stroke(range: segment.startM...segment.endM, color: segment.segment.kind.color.opacity(0.85), width: line - 1,
                       in: &context, transform: transform)
            }
        }
        for placement in placements where placement.isHard && placement.endM > distance - 50 {
            stroke(range: placement.startM...placement.endM, color: Theme.zone(placement.target), width: line + 2,
                   in: &context, transform: transform)
        }
        if !turnRoad.isEmpty {
            var path = Path()
            path.addLines(turnRoad.map { CGPoint(x: $0.x, y: $0.y) })
            context.stroke(path.applying(transform), with: .color(Theme.accent),
                           style: StrokeStyle(lineWidth: line - 1, lineCap: .round, dash: [4, 4]))
        }
        for junction in MinimapPaths.junctions {
            dot(frame.point(junction.x, junction.y), radius: zoom == .nearby ? 3.5 : 2,
                color: style.clean ? Theme.textSecondary.opacity(0.5) : Theme.World.signWhite, in: &context)
        }
        if let junction {
            let p = frame.point(junction.x, junction.y)
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(ink),
                           lineWidth: 2)
        }
        for segment in route.segments {
            let start = route.position(at: segment.startM)
            dot(frame.point(start.x, start.y), radius: 3.5, color: segment.segment.kind.color, in: &context)
        }
        var placed: [CGRect] = []
        if let course { drawCourse(course, in: &context, frame: frame, width: line, placed: &placed) }
        drawPack(in: &context, frame: frame)
        if style.marksAhead { labelMarks(in: &context, frame: frame, placed: &placed) }
        labelTowns(in: &context, frame: frame, placed: &placed)
        arrow(at: frame.point(here.x, here.y), heading: here.heading, in: &context)
    }

    private func drawPack(in context: inout GraphicsContext, frame: MinimapFrame) {
        for bot in pack {
            let position = route.position(at: bot), p = frame.point(position.x, position.y)
            // On the phone the riders are outlined dots, big enough to count at arm's length.
            if style.marksAhead || style.clean { dot(p, radius: 4.5, color: outline, in: &context) }
            dot(p, radius: style.marksAhead || style.clean ? 3 : 2.5, color: style.clean ? Theme.textSecondary : Theme.World.signWhite,
                in: &context)
        }
        for rival in rivals {
            let position = route.position(at: rival), p = frame.point(position.x, position.y)
            dot(p, radius: 5, color: outline, in: &context)
            dot(p, radius: 3.5, color: Theme.accent, in: &context)
        }
    }

    /// The towns' names beside them, nearest the middle first, each only where it overlaps none already placed.
    private func labelTowns(in context: inout GraphicsContext, frame: MinimapFrame, placed: inout [CGRect]) {
        let middle = CGPoint(x: frame.size.width / 2, y: frame.size.height / 2)
        let towns = MinimapPaths.towns.map { ($0, frame.point($0.x, $0.y)) }
            .filter { frame.contains($0.1, inset: 4) }
            .sorted { hypot($0.1.x - middle.x, $0.1.y - middle.y) < hypot($1.1.x - middle.x, $1.1.y - middle.y) }
        var shadowed = context
        if !style.clean { shadowed.addFilter(.shadow(color: Theme.World.cover.opacity(0.9), radius: 1.5)) }
        for (town, p) in towns {
            let text = shadowed.resolve(Text(town.name).font(style.labelFont.weight(.semibold))
                .foregroundStyle(style.clean ? Theme.textSecondary : Theme.World.signWhite))
            let size = text.measure(in: CGSize(width: 320, height: 60))
            let rect = CGRect(x: p.x - size.width / 2, y: p.y - size.height - 4, width: size.width, height: size.height)
            guard frame.contains(CGPoint(x: rect.minX, y: rect.minY)), frame.contains(CGPoint(x: rect.maxX, y: rect.maxY)),
                  !placed.contains(where: { $0.insetBy(dx: -3, dy: -1).intersects(rect) }) else { continue }
            placed.append(rect)
            shadowed.draw(text, in: rect)
        }
    }

    private func stroke(range: ClosedRange<Double>, color: Color, width: Double, in context: inout GraphicsContext,
                        transform: CGAffineTransform) {
        var path = Path()
        let points = stride(from: range.lowerBound, through: range.upperBound, by: Route.spacing).map { d -> CGPoint in
            let p = route.position(at: d)
            return CGPoint(x: p.x, y: p.y)
        }
        guard points.count > 1 else { return }
        path.addLines(points)
        context.stroke(path.applying(transform), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func dot(_ p: CGPoint, radius: Double, color: Color, in context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }

    /// You: a white arrow the way you ride, outlined so it reads over the route.
    private func arrow(at p: CGPoint, heading: Double, in context: inout GraphicsContext) {
        // The route's heading is counter-clockwise from east; the view's y runs down.
        let forward = CGPoint(x: cos(heading), y: -sin(heading)), side = CGPoint(x: -forward.y, y: forward.x)
        func at(_ f: Double, _ s: Double) -> CGPoint { CGPoint(x: p.x + forward.x * f + side.x * s, y: p.y + forward.y * f + side.y * s) }
        var path = Path()
        path.addLines([at(11, 0), at(-7, 7.5), at(-3, 0), at(-7, -7.5)])
        path.closeSubpath()
        context.stroke(path, with: .color(outline), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        context.fill(path, with: .color(ink))
    }
}

#Preview("Ride minimap, nearby") {
    let route = EngineRoutes.route(id: "three-walls")!
    MinimapBackdrop.prepare()
    let here = route.position(at: 2400)
    MinimapTiles.prepare(x: here.x, y: here.y)
    return RideMinimap(route: route, distance: 2400, pack: [2380, 2410, 2440, 2300], rivals: [2440])
        .frame(width: 220, height: 220)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .padding()
}

#Preview("Ride minimap, route") {
    let route = EngineRoutes.route(id: "three-walls")!
    MinimapBackdrop.prepare()
    return RideMinimap(route: route, distance: 2400, zoom: .route, pack: [2380, 2410])
        .frame(width: 220, height: 220)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .padding()
}

#Preview("Ride minimap, flat") {
    let route = EngineRoutes.route(id: "polder-classic")!
    let map = RideMinimap(route: route, distance: 3000, pack: [2980, 3010, 3040], style: .flat)
    MinimapBackdrop.prepare()
    map.prepareGround(size: CGSize(width: 900, height: 480))
    return map
        .frame(width: 900, height: 480)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row))
        .padding()
}
