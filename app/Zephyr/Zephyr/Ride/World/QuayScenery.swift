// Ride/World/QuayScenery.swift
// Zephyr
//
// The harbour towns' quays: a stone wall where the land meets the sea inside the town, with bollards and ladders and
// a paved apron behind, over a basin dredged deep, so the boats tie up at a quay instead of a beach.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// A 6.5 m length of quay wall facing +x: plain, with a bollard, with a ladder.
    static let quays: [SceneryMeshes] = (0..<3).map(quay)

    private static func quay(_ variant: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        let length: Float = 6.5, top: Float = 1.25
        out.rock.append(.box([-1.2, (top - 3.2) / 2, 0], size: [2.4, top + 3.2, length]))
        out.rock.append(.box([-0.3, top + 0.08, 0], size: [0.9, 0.16, length + 0.02]))
        // The paved apron behind it, flush with the coping over the ground's quay-height front (AeoliaLand.harbourFront).
        out.rock.append(.box([-4.6, top + 0.06, 0], size: [4.4, 0.28, length + 0.02]))
        switch variant {
        case 1:
            out.iron.append(.loft([[-0.55, top + 0.16, 0], [-0.55, top + 0.55, 0], [-0.55, top + 0.62, 0], [-0.55, top + 0.7, 0]],
                                  radii: [[0.16, 0.16], [0.12, 0.12], [0.2, 0.2], [0.17, 0.17]], sides: 10))
        case 2:
            for s: Float in [-1, 1] {
                out.iron.append(.box([0.1, top - 1.4, s * 0.25], size: [0.06, 3.4, 0.06]))
            }
            for k in 0..<10 {
                out.iron.append(.box([0.1, top - 2.9 + Float(k) * 0.32, 0], size: [0.05, 0.04, 0.5]))
            }
        default:
            break
        }
        return out
    }

    /// Quay walls along the shoreline inside each harbour town.
    static func quays(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let shore = IslandTerrain.seaLevel + 0.3, step = 5.0
        for town in settlements where town.kind == .harbour && town.coreM > 0 {
            let reach = town.spreadM
            let minX = max(key.minX, town.x - reach), maxX = min(key.minX + key.size, town.x + reach)
            let minY = max(key.minY, town.y - reach), maxY = min(key.minY + key.size, town.y + reach)
            guard minX < maxX, minY < maxY else { continue }
            var y = (minY / step).rounded(.down) * step
            while y < maxY {
                var x = (minX / step).rounded(.down) * step
                while x < maxX {
                    defer { x += step }
                    guard x >= minX, y >= minY, hypot(x - town.x, y - town.y) < reach else { continue }
                    let h = map.height(x: x, y: y)
                    // The last dry point before the water, whichever way the sea lies.
                    guard h >= shore, [(step, 0.0), (-step, 0), (0, step), (0, -step)].contains(where: { d in
                        map.height(x: x + d.0, y: y + d.1) < shore
                    }) else { continue }
                    let gx = map.height(x: x + 2, y: y) - map.height(x: x - 2, y: y)
                    let gy = map.height(x: x, y: y + 2) - map.height(x: x, y: y - 2)
                    guard hypot(gx, gy) > 0.01, !nearLandmark(x: x, y: y),
                          (map.nearestRoad(x: x, y: y)?.distanceM ?? 99) > 7 else { continue }
                    let seaward = Float(atan2(-gy, -gx)), sea = (x: -gx / hypot(gx, gy), y: -gy / hypot(gx, gy))
                    // Ripples in a flat shore turn the slope round; only a wall with land behind it and sea before it stands.
                    guard map.height(x: x - sea.x * 3, y: y - sea.y * 3) > map.height(x: x + sea.x * 3, y: y + sea.y * 3) else { continue }
                    let variant = Int(abs(x * 0.2 + y * 0.6).truncatingRemainder(dividingBy: 7)) % 3
                    out.place(.quay, variant: variant, quays[variant],
                              transform: place(x, y, IslandTerrain.seaLevel, turn: seaward, scale: 1))
                }
                y += step
            }
        }
    }
}
