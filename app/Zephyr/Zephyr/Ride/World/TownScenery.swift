// Ride/World/TownScenery.swift
// Zephyr
//
// The towns' houses: terraces shoulder to shoulder along the streets of each town's core, and houses here and there
// beyond it, their types by the town's character (ZephyrKit's `Town`).

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// Where houses stand: Aeolia's towns, and the climb islands' villages round their junctions.
    struct Settlement {
        let x: Double, y: Double
        let kind: Town.Kind
        let coreM: Double, spreadM: Double
    }

    static let settlements: [Settlement] = {
        let map = WorldMap.aeolia
        let islands = Set(map.islands.flatMap { [$0.footJunction, $0.topJunction] })
        return map.towns.compactMap { junction in
            if let town = Town.aeolia.first(where: { $0.junction == junction.id }) {
                return Settlement(x: junction.x, y: junction.y, kind: town.kind, coreM: town.coreM, spreadM: town.spreadM)
            }
            // The col, the beacon and the lighthouse stand alone; the islands' junctions keep a village.
            return !islands.contains(junction.id) ? nil : Settlement(x: junction.x, y: junction.y, kind: .village, coreM: 0, spreadM: 420)
        }
    }()

    static func settlement(x: Double, y: Double) -> Settlement? {
        settlements.filter { hypot($0.x - x, $0.y - y) < $0.spreadM }.min { hypot($0.x - x, $0.y - y) < hypot($1.x - x, $1.y - y) }
    }

    static func inTownCore(x: Double, y: Double) -> Bool {
        settlements.contains { $0.coreM > 0 && hypot($0.x - x, $0.y - y) < $0.coreM + 15 }
    }

    /// A house type for a spot outside the cores: farmhouses and cottages in hamlets, town houses near the harbours.
    static func scatteredHouse(_ kind: Town.Kind, pick: Int) -> Int {
        let mix: [Int] = switch kind {
        case .hamlet: [0, 2] + cottages
        case .village: [0, 1, 2, 3] + cottages
        case .harbour, .market: [0, 1, 3] + townHouses
        }
        return mix[pick % mix.count]
    }

    /// Each house type as a plain block under its roof, for towns seen from afar.
    static let farHouses: [SceneryMeshes] = houseStyles.map { style in
        var out = SceneryMeshes()
        out.wall.append(.box([0, style.height / 2 - 0.5, 0], size: [style.width, style.height + 1, style.length]))
        out.roof.append(WorldMesh.roof([0, style.height, 0], width: style.width, length: style.length, rise: style.width * style.pitch))
        return out
    }

    /// Past the level 1 tiles: the landmarks, and the towns' houses as blocks, so towns and the fort read from the hills.
    static func farScatter(_ key: TileKey, map: WorldMap) -> SceneryMeshes {
        var near = SceneryMeshes()
        var rng = SeededRandom(seed: UInt64(bitPattern: Int64(key.x &* 73_856_093 ^ key.y &* 19_349_663)) &+ 0xFA5)
        villages(key, map: map, rng: &rng, into: &near)
        var out = SceneryMeshes()
        for house in near.instances where house.kind == .house {
            out.place(.farHouse, variant: Int(house.variant), farHouses[Int(house.variant)], transform: house.transform)
        }
        landmarks(key, map: map, into: &out)
        return out
    }

    /// Terraces down both sides of each street in a town's core, every house facing the street.
    static func terraces(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for town in settlements where town.coreM > 0 {
            let reach = town.coreM + key.size
            guard abs(town.x - key.center.x) < reach, abs(town.y - key.center.y) < reach else { continue }
            for road in map.roads where map.decks[road.id] == nil {
                guard let first = road.samples.firstIndex(where: { hypot($0.x - town.x, $0.y - town.y) < town.coreM }),
                      let last = road.samples.lastIndex(where: { hypot($0.x - town.x, $0.y - town.y) < town.coreM }) else { continue }
                for side in [1.0, -1.0] {
                    terrace(road, from: Double(first) * Route.spacing, to: Double(last) * Route.spacing, side: side, town: town,
                            key: key, map: map, into: &out)
                }
            }
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func terrace(_ road: Road, from start: Double, to end: Double, side: Double, town: Settlement, key: TileKey,
                                map: WorldMap, into out: inout SceneryMeshes) {
        var metres = start, k = 0
        while metres < end {
            k += 1
            let hash = UInt64(road.id &* 7919 &+ k &* 104_729) &+ (side > 0 ? 0 : 0x9E37)
            var variant = townHouses[Int(hash % 3)]
            if town.kind == .harbour, hash % 7 == 0 { variant = warehouse }
            if town.kind == .village, hash % 4 == 0 { variant = 1 }
            let style = houseStyles[variant]
            let frontage = Double(style.length), depth = Double(style.width)
            let at = metres + frontage / 2
            metres += frontage + 0.3
            let p = point(on: road, at: at)
            let hw = road.halfWidth(at: at), lane = hw < 4
            let offset = hw + (lane ? 1.4 : 3.0) + depth / 2
            let right = (x: sin(p.heading), y: -cos(p.heading))
            let x = p.x + right.x * offset * side, y = p.y + right.y * offset * side
            guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size,
                  hypot(x - town.x, y - town.y) < town.coreM, p.elevation > 1.5, !nearLandmark(x: x, y: y),
                  !map.junctions.contains(where: { hypot($0.x - p.x, $0.y - p.y) < 26 }) else { continue }
            // Clear of every other street, front and back.
            let back = (x: x + right.x * depth / 2 * side, y: y + right.y * depth / 2 * side)
            guard let hit = map.nearestRoad(x: x, y: y), hit.road == road.id,
                  (map.nearestRoad(x: back.x, y: back.y)?.distanceM ?? 99) > offset else { continue }
            let transform = place(x, y, map.height(x: x, y: y) - 0.3, turn: Float(p.heading) + .pi / 2, scale: 1)
            out.place(.house, variant: variant, houses[variant], transform: transform)
        }
    }

    struct StreetPoint {
        let x: Double, y: Double, elevation: Double, heading: Double
    }

    static func point(on road: Road, at metres: Double) -> StreetPoint {
        let i = max(0, min(road.samples.count - 2, Int(metres / Route.spacing))), t = metres / Route.spacing - Double(i)
        let a = road.samples[i], b = road.samples[i + 1]
        return StreetPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, elevation: a.elevationM + (b.elevationM - a.elevationM) * t,
                           heading: atan2(b.y - a.y, b.x - a.x))
    }
}
