// Ride/RouteBuilderMap.swift
// Zephyr
//
// The route builder's map: OpenFreeMap's tiles painted in the world's colours, place names, the drawn route in the
// accent with its numbered points. Click to add a point or select one, click the line to insert one, drag a point
// to move it or the line to pull a new point out of it, Delete or the context menu to remove one; drag elsewhere to
// pan, pinch or the zoom buttons to zoom. Its
// attribution stays in the corner, as OpenMapTiles' and OpenStreetMap's licences ask.

import SwiftUI
import ZephyrKit

struct RouteBuilderMap: View {
    let model: RouteBuilderModel
    @State private var dragStart: MapCamera?
    @State private var zoomStart: MapCamera?
    /// A point or the line being dragged, drawn where the pointer is until it's let go and routed there.
    @State private var held: Held?
    @State private var hover: CGPoint?

    private struct Held: Equatable {
        let hold: RouteBuilderModel.Hold
        var location: CGPoint
    }

    var body: some View {
        GeometryReader { geo in
            // Read as the body runs, so the map redraws as tiles land.
            let revision = model.tiles.revision
            Canvas { context, size in
                _ = revision
                drawTiles(in: &context, size: size)
                drawRoute(in: &context, size: size)
                drawPlaces(in: &context, size: size)
            }
            .background(Theme.World.paint(.water))
            .contentShape(Rectangle())
            .gesture(drag(in: geo.size))
            .simultaneousGesture(magnify(in: geo.size))
            .onTapGesture(coordinateSpace: .local) { point in tap(point, in: geo.size) }
            .onContinuousHover { phase in
                if case .active(let point) = phase { hover = point } else { hover = nil }
            }
            .contextMenu { pointMenu(in: geo.size) }
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                guard model.selected != nil else { return .ignored }
                model.removeSelected()
                return .handled
            }
            .overlay(alignment: .topTrailing) { zoomButtons(in: geo.size) }
        }
        .overlay(alignment: .bottomTrailing) { attribution }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map")
        .accessibilityValue(model.drawn.isEmpty ? "No points yet" : "\(model.drawn.waypoints.count) points, \(Format.km(model.lapM))")
    }

    /// A click on a point selects it, on the line inserts a point there, anywhere else adds the next point.
    private func tap(_ point: CGPoint, in size: CGSize) {
        let location = model.camera.location(at: point, in: size)
        if let k = model.waypoint(at: point, in: size) {
            model.select(k)
        } else if let leg = model.leg(at: point, in: size) {
            model.insert(location, onLeg: leg)
        } else {
            model.select(nil)
            model.add(location)
        }
    }

    /// Dragging a point moves it, dragging the line pulls a new point out of it; dragging anywhere else pans the map.
    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStart == nil, held == nil {
                    let hold = model.hold(at: value.startLocation, in: size)
                    if hold != .map { held = Held(hold: hold, location: value.location) }
                }
                if held != nil {
                    held?.location = value.location
                    return
                }
                let start = dragStart ?? model.camera
                dragStart = start
                model.pan(by: value.translation, from: start)
            }
            .onEnded { value in
                let location = model.camera.location(at: value.location, in: size)
                switch held?.hold {
                case .point(let k): model.move(k, to: location)
                case .line(let leg): model.pullLine(leg, to: location)
                case .map, nil: break
                }
                held = nil
                dragStart = nil
            }
    }

    /// Remove point for the point under the pointer, or the selected one.
    @ViewBuilder private func pointMenu(in size: CGSize) -> some View {
        if let k = hover.flatMap({ model.waypoint(at: $0, in: size) }) ?? model.selected {
            Button("Remove point \(k + 1)", systemImage: "trash", role: .destructive) { model.remove(k) }
        }
    }

    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? model.camera
                zoomStart = start
                model.zoom(by: log2(value.magnification), from: start, in: size)
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func zoomButtons(in size: CGSize) -> some View {
        VStack(spacing: Theme.Spacing.sm) {
            GlassIconButton(symbol: "plus", label: "Zoom in", size: 36) { model.zoom(by: 1, from: model.camera, in: size) }
                .keyboardShortcut("=", modifiers: .command)
            GlassIconButton(symbol: "minus", label: "Zoom out", size: 36) { model.zoom(by: -1, from: model.camera, in: size) }
                .keyboardShortcut("-", modifiers: .command)
            if !model.drawn.isEmpty {
                GlassIconButton(symbol: "scope", label: "Show the whole route", size: 36) { model.frame(in: size) }
            }
        }
        .padding(Theme.Spacing.md)
    }

    private var attribution: some View {
        Text(EngineImports.attribution.first ?? "")
            .font(.caption2)
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 2)
            .background(Theme.surface.opacity(0.8), in: Capsule())
            .padding(Theme.Spacing.sm)
            .accessibilityLabel("Map data: \(EngineImports.attribution.first ?? "")")
    }

    private func drawTiles(in context: inout GraphicsContext, size: CGSize) {
        let camera = model.camera, wanted = camera.tiles(in: size)
        model.tiles.want(wanted)
        for tile in wanted {
            let rect = camera.rect(of: tile, in: size)
            if let painted = model.tiles.painted[tile] {
                context.draw(Image(decorative: painted.image, scale: 1).interpolation(.high), in: rect)
            } else if let (parent, painted) = model.tiles.stand(in: tile) {
                // A coarser tile stands in, clipped to this one's square, until it lands.
                var clipped = context
                clipped.clip(to: Path(rect))
                clipped.draw(Image(decorative: painted.image, scale: 1).interpolation(.medium), in: camera.rect(of: parent, in: size))
            } else {
                context.fill(Path(rect), with: .color(Theme.World.paint(.grass).opacity(0.5)))
            }
        }
    }

    private func drawRoute(in context: inout GraphicsContext, size: CGSize) {
        let camera = model.camera, line = model.drawn.line
        if line.count > 1 {
            var path = Path()
            path.addLines(line.map { camera.point($0, in: size) })
            context.stroke(path, with: .color(Theme.World.signWhite), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        if let held, case .line(let leg) = held.hold, let (a, b) = model.ends(ofLeg: leg) {
            drawPull(from: camera.point(a, in: size), to: camera.point(b, in: size), through: held.location, in: &context)
        }
        for (k, p) in model.drawn.waypoints.enumerated() {
            let dragged = held?.hold == .point(k)
            let c = dragged ? held!.location : camera.point(p, in: size)
            let picked = model.selected == k || dragged, r = picked ? 12.0 : 10.0
            let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(Theme.accent))
            context.stroke(circle, with: .color(Theme.World.signWhite), lineWidth: picked ? 4 : 2)
            let label = context.resolve(Text("\(k + 1)").font(.caption2.weight(.bold)).foregroundStyle(Theme.World.signWhite))
            context.draw(label, at: c)
        }
    }

    /// The line pulled out to the pointer: straight from the leg's two points until it's let go and routed.
    private func drawPull(from a: CGPoint, to b: CGPoint, through c: CGPoint, in context: inout GraphicsContext) {
        var path = Path()
        path.addLines([a, c, b])
        context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [8, 6]))
        let r = 8.0, circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        context.fill(circle, with: .color(Theme.accent))
        context.stroke(circle, with: .color(Theme.World.signWhite), lineWidth: 2)
    }

    /// Town and village names, most important first, each only where it overlaps none already placed.
    private func drawPlaces(in context: inout GraphicsContext, size: CGSize) {
        let camera = model.camera
        var places: [(MapPlace, CGPoint)] = []
        for tile in camera.tiles(in: size) {
            guard let painted = model.tiles.painted[tile] else { continue }
            let rect = camera.rect(of: tile, in: size)
            places += painted.places.map { ($0, CGPoint(x: rect.minX + $0.u * rect.width, y: rect.minY + $0.v * rect.height)) }
        }
        var placed: [CGRect] = []
        var shadowed = context
        shadowed.addFilter(.shadow(color: Theme.World.cover.opacity(0.9), radius: 1.5))
        for (place, p) in places.sorted(by: { $0.0.rank < $1.0.rank }) {
            let font: Font = place.rank == 0 ? .callout.weight(.bold) : place.rank == 1 ? .footnote.weight(.semibold) : .caption2
            let text = shadowed.resolve(Text(place.name).font(font).foregroundStyle(Theme.World.signWhite))
            let measured = text.measure(in: CGSize(width: 300, height: 40))
            let rect = CGRect(x: p.x - measured.width / 2, y: p.y - measured.height / 2, width: measured.width, height: measured.height)
            guard CGRect(origin: .zero, size: size).contains(rect),
                  !placed.contains(where: { $0.insetBy(dx: -6, dy: -2).intersects(rect) }) else { continue }
            placed.append(rect)
            shadowed.draw(text, in: rect)
        }
    }
}

#Preview("Route builder map, empty") {
    let app = AppSession.preview()
    RouteBuilderMap(model: RouteBuilderModel(store: app.importedRoutes, search: MockPlaceSearch()))
        .frame(width: 640, height: 420)
}
