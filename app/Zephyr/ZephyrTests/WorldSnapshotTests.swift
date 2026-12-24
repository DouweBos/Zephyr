import CoreGraphics
import Foundation
import ImageIO
import simd
import SwiftUI
import Testing
import UniformTypeIdentifiers
import ZephyrKit
@testable import Zephyr

/// Renders Zephyr Ride's generated assets to PNGs in `build/snapshots/world/` (and as test attachments), so the
/// world can be inspected as it's generated without running the app: each route's map and profile, and a shaded
/// bird's-eye view of its first kilometre's triangles.
@MainActor
struct WorldSnapshotTests {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../build/snapshots/world").standardized

    @Test(arguments: RouteLibrary.all.map(\.id))
    func routeSnapshots(id: String) throws {
        let route = try #require(RouteLibrary.route(id: id))
        let frame = WorldFrame(route: route)
        let chunk = WorldGeometry.chunk(0, frame: frame)
        #expect(chunk.meshes[.road].map { !$0.isEmpty } == true)
        let triangles = chunk.meshes.values.reduce(0) { $0 + $1.positions.count / 3 }
        #expect(triangles > 1000)
        try save(Self.chunkImage(chunk), name: "\(id)-chunk0")
        try save(Self.mapImage(route), name: "\(id)-map")
    }

    private func save(_ image: CGImage, name: String) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let url = Self.folder.appendingPathComponent("\(name).png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        Attachment.record(try Data(contentsOf: url), named: "\(name).png")
    }

    struct RGB { let r: CGFloat, g: CGFloat, b: CGFloat }

    static func rgb(_ color: Color) -> RGB {
        let resolved = color.resolve(in: EnvironmentValues())
        return RGB(r: CGFloat(resolved.red), g: CGFloat(resolved.green), b: CGFloat(resolved.blue))
    }

    static func context(_ width: Int, _ height: Int) -> CGContext {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rgbR = rgb(Theme.World.sky)
        let r = rgbR.r, g = rgbR.g, b = rgbR.b
        context.setFillColor(red: r, green: g, blue: b, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    struct Triangle {
        let surface: WorldSurface, a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>, normal: SIMD3<Float>
    }

    /// Oblique bird's-eye view, far triangles first, each shaded by how squarely it faces the sun.
    static func chunkImage(_ chunk: ChunkGeometry) -> CGImage {
        let size = 1400
        let all = chunk.meshes.flatMap { surface, mesh in
            stride(from: 0, to: mesh.positions.count, by: 3).map {
                Triangle(surface: surface, a: mesh.positions[$0], b: mesh.positions[$0 + 1], c: mesh.positions[$0 + 2],
                         normal: mesh.normals[$0])
            }
        }
        let center = all.reduce(SIMD3<Float>.zero) { $0 + $1.a } / Float(max(1, all.count))
        let sun = simd_normalize(SIMD3<Float>(-0.4, 0.8, 0.3))
        func project(_ p: SIMD3<Float>) -> CGPoint {
            let q = p - center
            return CGPoint(x: CGFloat(q.x - q.z) * 0.55 + CGFloat(size) / 2, y: CGFloat(size) / 2 + CGFloat(q.x + q.z) * 0.3 + CGFloat(q.y) * 1.2)
        }
        let context = context(size, size)
        for triangle in all.sorted(by: { ($0.a.x + $0.a.z) > ($1.a.x + $1.a.z) }) {
            let (surface, a, b, c, normal) = (triangle.surface, triangle.a, triangle.b, triangle.c, triangle.normal)
            let light = CGFloat(0.45 + 0.55 * max(0, simd_dot(normal, sun)))
            let rgbR = rgb(Theme.World.color(surface))
            let r = rgbR.r, g = rgbR.g, bl = rgbR.b
            context.setFillColor(red: r * light, green: g * light, blue: bl * light, alpha: 1)
            context.beginPath()
            context.move(to: project(a))
            context.addLine(to: project(b))
            context.addLine(to: project(c))
            context.closePath()
            context.fillPath()
        }
        return context.makeImage()!
    }

    /// The loop from above with its climbs, and its elevation profile underneath.
    static func mapImage(_ route: Route) -> CGImage {
        let width = 900, height = 1100
        let context = context(width, height)
        let xs = route.points.map(\.x), ys = route.points.map(\.y)
        let span = max((xs.max()! - xs.min()!), (ys.max()! - ys.min()!))
        func map(_ p: RoutePoint) -> CGPoint {
            CGPoint(x: 50 + (p.x - xs.min()!) / span * 800, y: 250 + (p.y - ys.min()!) / span * 800)
        }
        context.setLineWidth(5)
        let rgbR = rgb(Theme.World.color(.road))
        let r = rgbR.r, g = rgbR.g, b = rgbR.b
        context.setStrokeColor(red: r, green: g, blue: b, alpha: 1)
        context.addLines(between: route.points.map(map))
        context.strokePath()
        let rgbWr = rgb(Theme.warning)
        let wr = rgbWr.r, wg = rgbWr.g, wb = rgbWr.b
        context.setStrokeColor(red: wr, green: wg, blue: wb, alpha: 1)
        for climb in route.climbs {
            context.addLines(between: route.points.filter { $0.distanceM >= climb.startM && $0.distanceM < climb.endM }.map(map))
            context.strokePath()
        }
        let low = route.points.map(\.elevationM).min()!, high = max(route.points.map(\.elevationM).max()!, low + 50)
        context.setStrokeColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1)
        context.setLineWidth(2)
        context.addLines(between: route.points.map {
            CGPoint(x: 50 + $0.distanceM / route.lengthM * 800, y: 30 + ($0.elevationM - low) / (high - low) * 180)
        })
        context.strokePath()
        return context.makeImage()!
    }
}
