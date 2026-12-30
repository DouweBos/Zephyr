// Ride/RouteBuilderMapPainter.swift
// Zephyr
//
// Paints one of the route builder's map tiles in the world's paints, off the main actor: the engine says what each
// shape is (land, fields and woods, towns, water, the roads by class) and this only colours it. Place names are drawn
// over the tiles by the map, so they stay upright and sharp.

import CoreGraphics
import SwiftUI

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

    /// The tile's picture and its places, from the engine's tile ready to paint (ride_builder_map_tile).
    nonisolated static func paint(_ json: Data, palette: Palette) -> (image: CGImage?, places: [MapPlace]) {
        let size = pixels
        guard let tile = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (nil, []) }
        // The tile's grid runs y down.
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: 1, y: -1)
        // A tile the server doesn't have is open sea.
        let sea = tile["sea"] as? Bool ?? true
        ctx.setFillColor(sea ? palette.water : palette.land)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let s = Double(size), zoom = tile["zoom"] as? Int ?? 14
        let thin = min(1, max(0.4, pow(1.4, Double(zoom - 14))))
        func path(_ runs: [[Double]], closed: Bool) -> CGMutablePath {
            let path = CGMutablePath()
            for flat in runs {
                let points = stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0] * s, y: flat[$0 + 1] * s) }
                path.addLines(between: points)
                if closed { path.closeSubpath() }
            }
            return path
        }
        for shape in tile["shapes"] as? [[String: Any]] ?? [] {
            if let paint = shape["fill"] as? String, let color = palette.color(paint) {
                ctx.addPath(path(shape["rings"] as? [[Double]] ?? [], closed: true))
                ctx.setFillColor(color)
                ctx.fillPath(using: .evenOdd)
            } else if let paint = shape["line"] as? String, let color = palette.color(paint) {
                ctx.addPath(path(shape["runs"] as? [[Double]] ?? [], closed: false))
                ctx.setStrokeColor(color)
                ctx.setLineWidth((shape["width"] as? Double ?? 1) * thin * 2)
                ctx.setLineDash(phase: 0, lengths: shape["dashed"] as? Bool == true ? [4, 4] : [])
                ctx.strokePath()
            }
        }
        let places = (tile["places"] as? [[String: Any]] ?? []).compactMap { p -> MapPlace? in
            guard let name = p["name"] as? String, let rank = p["rank"] as? Int, let u = p["u"] as? Double, let v = p["v"] as? Double
            else { return nil }
            return MapPlace(name: name, rank: rank, u: u, v: v)
        }
        return (ctx.makeImage(), places)
    }
}

extension RouteBuilderMapPainter.Palette {
    /// The engine's paint names in the world's colours.
    nonisolated func color(_ paint: String) -> CGColor? {
        switch paint {
        case "land": land
        case "field": field
        case "wood": wood
        case "park": park
        case "rock": rock
        case "sand": sand
        case "snow": snow
        case "water": water
        case "wetland": wetland
        case "town": town
        case "building": building
        case "road": road
        case "motorway": motorway
        case "cycleway": cycleway
        default: nil
        }
    }
}
