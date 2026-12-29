// Ride/RouteBuilderMapPainter.swift
// Zephyr
//
// Paints one of OpenFreeMap's vector tiles for the route builder's map in the world's paints: land, fields and
// woods, towns, water, then the roads by class (cycleways in the cycle lane's red, motorways, which aren't ridden,
// in asphalt grey), off the main actor. Place names are drawn over the tiles by the map, so they stay upright and sharp.

import CoreGraphics
import SwiftUI
import ZephyrKit

/// A town or village's name on the builder's map, where it falls in its tile.
struct MapPlace: Sendable, Equatable {
    let name: String
    /// Lower is more important: cities first, hamlets last.
    let rank: Int
    let u: Double, v: Double
}

enum RouteBuilderMapPainter {
    nonisolated static let pixels = 512

    nonisolated struct Palette: Sendable {
        let land, field, wood, park, rock, sand, snow, water, wetland, town, building, road, motorway, cycleway: CGColor

        @MainActor init() {
            func cg(_ color: Color, _ opacity: Double = 1) -> CGColor {
                let c = color.resolve(in: EnvironmentValues())
                return CGColor(srgbRed: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: CGFloat(opacity))
            }
            land = cg(Theme.World.paint(.grass))
            field = cg(Theme.World.paint(.field))
            wood = cg(Theme.World.paint(.foliage))
            park = cg(Theme.World.paint(.foliageLight))
            rock = cg(Theme.World.paint(.rock))
            sand = cg(Theme.World.paint(.sand))
            snow = cg(Theme.World.paint(.snow))
            water = cg(Theme.World.paint(.water))
            wetland = cg(Theme.World.paint(.waterShallow))
            town = cg(Theme.World.roof, 0.35)
            building = cg(Theme.World.roof, 0.6)
            road = cg(Theme.World.paint(.roadLine))
            motorway = cg(Theme.World.paint(.road))
            cycleway = cg(Theme.World.paint(.lane))
        }
    }

    /// The tile's picture and its places.
    nonisolated static func paint(_ tile: VectorTile?, zoom: Int, palette: Palette) -> (image: CGImage?, places: [MapPlace]) {
        let size = pixels
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (nil, []) }
        // The tile's grid runs y down.
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: 1, y: -1)
        // A tile the server doesn't have is open sea.
        ctx.setFillColor(tile == nil ? palette.water : palette.land)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        guard let tile else { return (ctx.makeImage(), []) }
        fill(tile["landcover"], ctx) { landcover($0, palette) }
        fill(tile["park"], ctx) { _ in palette.park }
        fill(tile["landuse"], ctx) { cls in
            ["residential", "commercial", "industrial", "retail", "suburb", "quarter", "neighbourhood", "village"].contains(cls)
                ? palette.town : nil
        }
        fill(tile["water"], ctx) { _ in palette.water }
        stroke(tile["waterway"], ctx, zoom: zoom) { LineStyle(color: palette.water, width: $0 == "river" ? 2.5 : 1) }
        if zoom >= 14 { fill(tile["building"], ctx) { _ in palette.building } }
        stroke(tile["transportation"], ctx, zoom: zoom) { road($0, palette) }
        return (ctx.makeImage(), places(tile["place"], zoom: zoom))
    }

    nonisolated struct LineStyle {
        let color: CGColor
        /// Points at zoom 14.
        let width: Double
        var dashed = false
    }

    nonisolated private static func landcover(_ cls: String, _ palette: Palette) -> CGColor? {
        switch cls {
        case "wood", "forest": palette.wood
        case "farmland": palette.field
        case "grass", "meadow": palette.land
        case "wetland": palette.wetland
        case "rock": palette.rock
        case "sand", "beach": palette.sand
        case "ice", "glacier": palette.snow
        default: nil
        }
    }

    nonisolated private static func road(_ cls: String, _ palette: Palette) -> LineStyle? {
        switch cls {
        case "motorway": LineStyle(color: palette.motorway, width: 3.5)
        case "trunk", "primary": LineStyle(color: palette.road, width: 3)
        case "secondary": LineStyle(color: palette.road, width: 2.6)
        case "tertiary": LineStyle(color: palette.road, width: 2.2)
        case "minor": LineStyle(color: palette.road, width: 1.6)
        case "service", "track": LineStyle(color: palette.road, width: 1, dashed: cls == "track")
        case "path": LineStyle(color: palette.cycleway, width: 1, dashed: true)
        default: nil
        }
    }

    nonisolated private static func scale(_ layer: VectorTile.Layer) -> Double { Double(pixels) / layer.extent }

    nonisolated private static func fill(_ layer: VectorTile.Layer?, _ ctx: CGContext, color: (String) -> CGColor?) {
        guard let layer else { return }
        let s = scale(layer)
        for f in layer.features where f.kind == .polygon {
            guard let c = color(f.string("class") ?? "") else { continue }
            let path = CGMutablePath()
            for ring in f.geometry where ring.count > 2 {
                path.addLines(between: ring.map { CGPoint(x: $0.x * s, y: $0.y * s) })
                path.closeSubpath()
            }
            ctx.addPath(path)
            ctx.setFillColor(c)
            ctx.fillPath(using: .evenOdd)
        }
    }

    /// Lines, `width` in points at zoom 14 and thinner further out.
    nonisolated private static func stroke(_ layer: VectorTile.Layer?, _ ctx: CGContext, zoom: Int,
                                           style: (String) -> LineStyle?) {
        guard let layer else { return }
        let s = scale(layer), thin = min(1, max(0.4, pow(1.4, Double(zoom - 14))))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for f in layer.features where f.kind == .line {
            let cls = f.string("class") ?? ""
            guard let line = style(cls) else { continue }
            // Paths only where bikes ride them, as the router does.
            if cls == "path", f.string("subclass") != "cycleway", !["yes", "designated"].contains(f.string("bicycle") ?? "") { continue }
            let path = CGMutablePath()
            for run in f.geometry where run.count > 1 { path.addLines(between: run.map { CGPoint(x: $0.x * s, y: $0.y * s) }) }
            ctx.addPath(path)
            ctx.setStrokeColor(line.color)
            ctx.setLineWidth(line.width * thin * 2)
            ctx.setLineDash(phase: 0, lengths: line.dashed ? [4, 4] : [])
            ctx.strokePath()
        }
    }

    nonisolated private static func places(_ layer: VectorTile.Layer?, zoom: Int) -> [MapPlace] {
        guard let layer else { return [] }
        let ranks = ["city": 0, "town": 1, "village": 2, "suburb": 3, "hamlet": 3]
        // Villages from zoom 11, hamlets and suburbs from 13, so the map isn't buried in names.
        let deepest = zoom >= 13 ? 3 : zoom >= 11 ? 2 : zoom >= 8 ? 1 : 0
        return layer.features.compactMap { f in
            guard f.kind == .point, let name = f.string("name"), let rank = ranks[f.string("class") ?? ""], rank <= deepest,
                  let p = f.geometry.first?.first, (0...layer.extent).contains(p.x), (0...layer.extent).contains(p.y) else { return nil }
            return MapPlace(name: name, rank: rank, u: p.x / layer.extent, v: p.y / layer.extent)
        }
    }
}
