import CoreGraphics
import Foundation
import simd
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Maps of Zephyr Ride's island, drawn straight from the generated data: the whole island shaded by height with its
/// roads and junctions, and each route over it with its profile. Written to `build/snapshots/world/`.
@MainActor
struct WorldSnapshotTests {
    private let map = WorldMap.aeolia

    @Test func islandMap() throws {
        let image = Self.island(map: map, highlight: nil)
        try SnapshotWriter.save(image, name: "island-map")
    }

    @Test(arguments: EngineRoutes.all.map(\.id))
    func routeMap(id: String) throws {
        let route = try #require(EngineRoutes.route(id: id))
        try SnapshotWriter.save(Self.island(map: map, highlight: route, size: 900), name: "route-\(id)")
    }

    // MARK: Drawing

    /// Aeolia and the classic climbs' islands off its coast.
    static let extent = (minX: -26_000.0, maxX: 30_000.0, minY: -22_000.0, maxY: 33_000.0)

    static func rgb(_ color: Color) -> SIMD3<Double> {
        let c = color.resolve(in: EnvironmentValues())
        return SIMD3(Double(c.red), Double(c.green), Double(c.blue))
    }

    static var shaded: [Int: [UInt8]] = [:]

    /// Hill-shaded terrain colored like the world's shader would at a glance, with the roads over it.
    static func island(map: WorldMap, highlight: Route?, size: Int = 1800) -> CGImage {
        let width = size, height = Int(Double(size) * (extent.maxY - extent.minY) / (extent.maxX - extent.minX))
        let profileHeight = highlight == nil ? 0 : 160
        let terrain = shaded[size] ?? shade(width: width, height: height)
        shaded[size] = terrain
        var pixels = terrain + [UInt8](repeating: 255, count: width * profileHeight * 4)
        let mpp = (extent.maxX - extent.minX) / Double(width)
        let context = CGContext(data: &pixels, width: width, height: height + profileHeight, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(map: map, highlight: highlight, in: context, width: width, profileHeight: profileHeight, mpp: mpp)
        return context.makeImage()!
    }

    static func shade(width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let sea = rgb(Theme.World.paint(.water)), shallow = rgb(Theme.World.paint(.waterShallow))
        let grass = rgb(Theme.World.paint(.grass)), dry = rgb(Theme.World.paint(.grassDry))
        let rock = rgb(Theme.World.paint(.rock)), snow = rgb(Theme.World.paint(.snow)), sand = rgb(Theme.World.paint(.sand))
        let field = rgb(Theme.World.paint(.field)), forest = rgb(Theme.World.paint(.foliage))
        let light = simd_normalize(SIMD3<Double>(-0.6, 0.6, 0.55))
        let mpp = (extent.maxX - extent.minX) / Double(width)
        for row in 0..<height {
            for column in 0..<width {
                let x = extent.minX + (Double(column) + 0.5) * mpp, y = extent.maxY - (Double(row) + 0.5) * mpp
                let map = WorldMap.aeolia
                let h = map.terrain(x: x, y: y)
                var c: SIMD3<Double>
                if h < IslandTerrain.seaLevel {
                    c = simd_mix(shallow, sea, SIMD3(repeating: min(1, -h / 25)))
                } else {
                    let hx = map.terrain(x: x + mpp, y: y), hy = map.terrain(x: x, y: y + mpp)
                    let island = map.island(x: x, y: y), cover = island?.cover(x: x, y: y)
                    // Islands keep real altitudes: their zones come from land cover rather than Aeolia's heights.
                    let high = island == nil ? h : 0
                    let normal = simd_normalize(SIMD3(-(hx - h) / mpp, 1, -(hy - h) / mpp))
                    let slope = 1 - normal.y
                    c = simd_mix(grass, dry, SIMD3(repeating: smoothstep(150, 500, h) * 0.6))
                    c = simd_mix(c, field, SIMD3(repeating: IslandTerrain.polder(x: x, y: y) * 0.5))
                    let woods = island == nil ? IslandTerrain.forest(x: x, y: y, elevationM: h) : cover == .forest ? 1 : 0
                    c = simd_mix(c, forest, SIMD3(repeating: woods * 0.7))
                    let bare = cover == .rock ? 0.8 : smoothstep(950, 1250, high) * 0.7
                    c = simd_mix(c, rock, SIMD3(repeating: min(1, smoothstep(0.3, 0.5, slope) + bare)))
                    c = simd_mix(c, snow, SIMD3(repeating: smoothstep(1280, 1380, high)))
                    c = simd_mix(c, sand, SIMD3(repeating: smoothstep(4, 1.5, h)))
                    c *= 0.55 + 0.6 * max(0, simd_dot(normal, light))
                }
                let k = (row * width + column) * 4
                pixels[k] = UInt8(max(0, min(255, c.x * 255)))
                pixels[k + 1] = UInt8(max(0, min(255, c.y * 255)))
                pixels[k + 2] = UInt8(max(0, min(255, c.z * 255)))
            }
        }
        return pixels
    }

    // swiftlint:disable:next function_parameter_count
    static func draw(map: WorldMap, highlight: Route?, in context: CGContext, width: Int, profileHeight: Int, mpp: Double) {
        // CoreGraphics draws y up; the bitmap's first row is the top of the island.
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: (x - extent.minX) / mpp, y: Double(profileHeight) + (y - extent.minY) / mpp)
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let roadColor = rgb(Theme.World.paint(.roadLine))
        for road in map.roads {
            context.setStrokeColor(red: roadColor.x, green: roadColor.y, blue: roadColor.z, alpha: highlight == nil ? 0.95 : 0.55)
            context.setLineWidth(highlight == nil ? 3 : 2)
            context.addLines(between: road.samples.map { point($0.x, $0.y) })
            context.strokePath()
        }
        if let route = highlight {
            let lane = rgb(Theme.World.paint(.lane))
            context.setStrokeColor(red: lane.x, green: lane.y, blue: lane.z, alpha: 1)
            context.setLineWidth(5)
            context.addLines(between: route.points.map { point($0.x, $0.y) })
            context.strokePath()
            drawProfile(route, in: context, width: width, height: profileHeight)
        }
        for junction in map.junctions {
            let p = point(junction.x, junction.y)
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fillEllipse(in: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
            context.setFillColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1)
            context.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }
    }

    static func drawProfile(_ route: Route, in context: CGContext, width: Int, height: Int) {
        let top = route.points.map(\.elevationM).max() ?? 1
        let margin = 16.0
        context.setFillColor(red: 0.96, green: 0.96, blue: 0.95, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let points = route.points.enumerated().map { k, p in
            CGPoint(x: margin + Double(k) / Double(route.points.count) * (Double(width) - margin * 2),
                    y: margin + p.elevationM / max(1, top) * (Double(height) - margin * 2))
        }
        let accent = rgb(Theme.World.paint(.lane))
        for climb in route.climbs {
            let x0 = margin + climb.startM / route.lengthM * (Double(width) - margin * 2)
            let x1 = margin + climb.endM / route.lengthM * (Double(width) - margin * 2)
            context.setFillColor(red: accent.x, green: accent.y, blue: accent.z, alpha: 0.18)
            context.fill(CGRect(x: x0, y: margin, width: x1 - x0, height: Double(height) - margin * 2))
        }
        context.setStrokeColor(red: 0.2, green: 0.22, blue: 0.25, alpha: 1)
        context.setLineWidth(2)
        context.addLines(between: points)
        context.strokePath()
    }
}
