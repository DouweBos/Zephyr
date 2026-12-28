// Ride/World/QuayScenery.swift
// Zephyr
//
// The harbour towns' quays: a stone wall where the land meets the sea inside the town, with bollards and ladders and
// a paved quay behind it to the street (WorldMap.harbourBasin), so the boats tie up at a quay instead of a beach.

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
        // The paved quay behind it, flush with the coping, back to the street's pavement (WorldMap.quayWidthM).
        out.rock.append(.box([-4.9, top + 0.02, 0], size: [8.6, 0.36, length + 0.02]))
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

    /// Quay walls inside each harbour town: along its streets where the basin comes to them, and on the old shore.
    static func quays(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        streetQuays(key, map: map, into: &out)
        let shore = IslandTerrain.seaLevel + 0.3, step = 5.0
        for town in settlements where town.kind == .harbour && town.coreM > 0 {
            let reach = max(town.spreadM, WorldMap.basinRadiusM)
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
                    // A street's own quay is laid along it (streetQuays).
                    guard hypot(gx, gy) > 0.01, !nearLandmark(x: x, y: y),
                          map.nearestRoad(x: x, y: y).map({ $0.distanceM - $0.halfWidth > WorldMap.quayWidthM + 8 }) ?? true
                    else { continue }
                    let seaward = Float(atan2(-gy, -gx)), sea = (x: -gx / hypot(gx, gy), y: -gy / hypot(gx, gy))
                    // Ripples in a flat shore turn the slope round; only a wall with land behind it and sea before it stands,
                    // and only on a low shore, not at a cliff's foot.
                    let behind = map.height(x: x - sea.x * 3, y: y - sea.y * 3)
                    guard behind > map.height(x: x + sea.x * 3, y: y + sea.y * 3), behind < 2.5 else { continue }
                    let variant = Int(abs(x * 0.2 + y * 0.6).truncatingRemainder(dividingBy: 7)) % 3
                    out.place(.quay, variant: variant, quays[variant],
                              transform: place(x, y, IslandTerrain.seaLevel, turn: seaward, scale: 1))
                }
                y += step
            }
        }
    }

    /// Where a harbour's basin comes to a street (WorldMap.harbourBasin), a wall runs along it the quay's width out, its
    /// face just past the basin's edge so the dug bank stays behind it and the coping level with the pavement.
    private static func streetQuays(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let towns = settlements.filter { $0.kind == .harbour && $0.coreM > 0 }, reach = WorldMap.basinRadiusM, step = 6.2
        for road in map.roads where map.decks[road.id] == nil {
            guard road.samples.contains(where: { s in towns.contains { hypot($0.x - s.x, $0.y - s.y) < reach } }) else { continue }
            var metres = 0.0
            while metres < road.lengthM {
                defer { metres += step }
                let p = point(on: road, at: metres)
                guard abs(p.x - key.center.x) < key.size / 2 + 20, abs(p.y - key.center.y) < key.size / 2 + 20,
                      towns.contains(where: { hypot($0.x - p.x, $0.y - p.y) < reach }) else { continue }
                let edge = road.halfWidth(at: metres) + WorldMap.quayWidthM
                for side in [1.0, -1.0] {
                    let right = (x: sin(p.heading) * side, y: -cos(p.heading) * side)
                    let at = { (d: Double) in (x: p.x + right.x * d, y: p.y + right.y * d) }
                    let face = at(edge + 3), dry = at(edge - 2), deep = at(edge + 6)
                    guard face.x >= key.minX, face.x < key.minX + key.size, face.y >= key.minY, face.y < key.minY + key.size,
                          map.nearestRoad(x: face.x, y: face.y)?.road == road.id,
                          map.height(x: dry.x, y: dry.y) > IslandTerrain.seaLevel + 0.8,
                          map.height(x: deep.x, y: deep.y) < IslandTerrain.seaLevel - 2, !nearLandmark(x: face.x, y: face.y)
                    else { continue }
                    let variant = (Int(metres / step) * 5 + (side > 0 ? 1 : 0)) % 7 % 3
                    let land = map.height(x: dry.x, y: dry.y)
                    out.place(.quay, variant: variant, quays[variant],
                              transform: place(face.x, face.y, land - 1.25, turn: Float(atan2(right.y, right.x)), scale: 1))
                }
            }
        }
    }
}
