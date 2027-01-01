// Ride/Engine/EngineMinimap.swift
// Zephyr
//
// The minimap's ground and lines from the ride engine (ride_engine_minimap_*): land and sea painted from the world the
// ride draws, each climb's island where the engine moors it, and its roads, junctions, towns and tunnels.

import CoreGraphics
import Foundation
import RideEngineC

nonisolated enum EngineMinimap {
    struct Features: Sendable {
        struct Town: Sendable {
            let name: String, x: Double, y: Double, radiusM: Double
        }

        var roads: [[CGPoint]] = []
        var junctions: [CGPoint] = []
        var towns: [Town] = []
        /// Each tunnel's stretch of its road, portal to portal, for the map to dash.
        var tunnels: [[CGPoint]] = []
    }

    /// Which world the engine draws: it changes when imported islands are moored and the world is built again.
    static var world: UInt64 {
        guard EngineRoutes.loadDesign() else { return 0 }
        return ride_engine_minimap_world()
    }

    /// Aeolia grown to every island moored in the world, world metres.
    static func extent() -> MinimapBackdrop.Extent? {
        guard EngineRoutes.loadDesign() else { return nil }
        var e = [Double](repeating: 0, count: 4)
        guard ride_engine_minimap_extent(&e) == 0 else { return nil }
        return MinimapBackdrop.Extent(minX: e[0], maxX: e[1], minY: e[2], maxY: e[3])
    }

    // swiftlint:disable:next function_parameter_count
    static func paint(_ palette: MinimapBackdrop.Palette, minX: Double, maxY: Double, width: Int, height: Int, metresPerPixel: Double,
                      detail: Bool, look: MinimapBackdrop.Look) -> CGImage? {
        guard EngineRoutes.loadDesign(), width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let code: UInt8 = switch look {
        case .painted: 0
        case .shape: 1
        case .clean: 2
        }
        let painted = palette.numbers.withUnsafeBufferPointer { colours in
            ride_engine_minimap_paint(colours.baseAddress, minX, maxY, UInt32(width), UInt32(height), metresPerPixel, detail ? 1 : 0,
                                      code, &pixels)
        }
        guard painted == 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        return context.makeImage()
    }

    static func features() -> Features {
        guard EngineRoutes.loadDesign(), let text = ride_engine_minimap_features(),
              let json = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String: Any] else { return Features() }
        let lines = { (key: String) in
            (json[key] as? [[NSNumber]] ?? []).map { flat in
                stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0].doubleValue, y: flat[$0 + 1].doubleValue) }
            }
        }
        let roads = lines("roads")
        let junctions = (json["junctions"] as? [[NSNumber]] ?? []).compactMap { p in
            p.count == 2 ? CGPoint(x: p[0].doubleValue, y: p[1].doubleValue) : nil
        }
        let towns = (json["towns"] as? [[String: Any]] ?? []).compactMap { t -> Features.Town? in
            guard let name = t["name"] as? String, let x = t["x"] as? Double, let y = t["y"] as? Double else { return nil }
            return Features.Town(name: name, x: x, y: y, radiusM: t["radiusM"] as? Double ?? 120)
        }
        return Features(roads: roads, junctions: junctions, towns: towns, tunnels: lines("tunnels"))
    }
}
