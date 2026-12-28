// Ride/World/ClimbVillages.swift
// Zephyr
//
// The classic climbs' villages, each in its own country's way: Bédoin's stone houses under plane trees with a café
// terrace, Huez's chalets and the ski station's apartment blocks at the Alpe with a chapel at a hairpin, hotels on
// the Stelvio's pass, and Flemish farmsteads along the Koppenberg's lanes. Houses line the climb road where its map
// says village (and where the real places stand), fronts to the road.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// Where a climb's houses stand beyond what its map calls village: real altitudes (or metres from the foot) on
    /// the climb road, and the houses built there.
    struct VillageStretch {
        let island: String
        let altitudes: ClosedRange<Double>
        let mix: [ClimbHouse]
        /// Metres between houses along the road, before a little give.
        var spacing: Double = 26
        /// Fill the stretch whatever the map's cover says.
        var forced = false
    }

    static let villageStretches: [VillageStretch] = [
        VillageStretch(island: "ventoux-bedoin", altitudes: 0...340, mix: [.stoneHouse, .tallStoneHouse, .plasterHouse, .stoneHouse],
                       spacing: 17, forced: true),
        // La Garde's hamlet round the sixteenth hairpin and Huez village between the sixth and fifth, built whatever the
        // map says; elsewhere chalets stand where it says village.
        VillageStretch(island: "alpe-dhuez", altitudes: 0...1009, mix: [.chalet, .chalet, .plasterHouse]),
        VillageStretch(island: "alpe-dhuez", altitudes: 1010...1060, mix: [.chalet, .plasterHouse], spacing: 30, forced: true),
        VillageStretch(island: "alpe-dhuez", altitudes: 1061...1479, mix: [.chalet, .chalet, .plasterHouse]),
        VillageStretch(island: "alpe-dhuez", altitudes: 1480...1600, mix: [.chalet, .plasterHouse, .chalet], spacing: 20, forced: true),
        VillageStretch(island: "alpe-dhuez", altitudes: 1601...1699, mix: [.chalet, .chalet, .plasterHouse]),
        VillageStretch(island: "alpe-dhuez", altitudes: 1700...1900, mix: [.apartments, .chalet, .apartments, .chalet], spacing: 38),
        // Prato's street at the foot, then chalets where the map says village.
        VillageStretch(island: "stelvio-prato", altitudes: 0...935, mix: [.plasterHouse, .chalet, .plasterHouse], spacing: 20, forced: true),
        VillageStretch(island: "stelvio-prato", altitudes: 961...2600, mix: [.chalet, .plasterHouse]),
        VillageStretch(island: "stelvio-prato", altitudes: 2680...2800, mix: [.passHotel], spacing: 30, forced: true),
        VillageStretch(island: "koppenberg", altitudes: -50...200, mix: [.farmhouse, .barn], spacing: 230, forced: true)
    ]

    /// A bundled climb's own stretches; an imported route's houses stand wherever its map says village, chalets in
    /// the mountains and plastered and stone houses lower down.
    static func villageStretches(for island: ClimbIsland) -> [VillageStretch] {
        guard island.climb.isImported else { return villageStretches.filter { $0.island == island.id } }
        let high = (island.climb.road.map(\.elevationM).max() ?? 0) > 1000
        return [VillageStretch(island: island.id, altitudes: -500...9000,
                               mix: high ? [.chalet, .plasterHouse, .chalet] : [.plasterHouse, .stoneHouse, .plasterHouse, .tallStoneHouse],
                               spacing: 22)]
    }

    /// Every climb island's houses, café, chapel and pass sign in the tile.
    static func climbVillages(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for island in map.islands {
            guard key.minX < island.maxX + 50, key.minX + key.size > island.minX - 50, key.minY < island.maxY + 50,
                  key.minY + key.size > island.minY - 50,
                  let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { continue }
            for stretch in villageStretches(for: island) {
                houses(stretch, island: island, road: road, key: key, map: map, into: &out)
            }
            if island.id == "stelvio-prato" { passHotels(island, road: road, key: key, map: map, into: &out) }
            if key.level <= 1 { climbFeatures(island, road: road, key: key, map: map, into: &out) }
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func houses(_ stretch: VillageStretch, island: ClimbIsland, road: Road, key: TileKey, map: WorldMap,
                               into out: inout SceneryMeshes) {
        let s = road.samples, hw = road.halfWidth
        // Houses keep clear of the chapel and the other one-offs.
        let clearOf = oneOffs(island, road: road).filter { $0.feature != .terrace }.map { Double($0.at.i) * Route.spacing }
        for side in [1.0, -1.0] {
            var metres = 40.0 + (side > 0 ? 0 : stretch.spacing / 2), count = 0
            while metres < road.lengthM - 20 {
                let i = Int(metres / Route.spacing), a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)]
                let pick = Int(metres * 7.3 + side * 13) & 0x7FFF
                let house = stretch.mix[pick % stretch.mix.count], size = house.size
                defer { metres += stretch.spacing * (0.85 + Double(pick % 7) * 0.05) + Double(size.z) * (stretch.forced ? 0 : 1) }
                count += 1
                guard clearOf.allSatisfy({ abs($0 - metres) > 35 }) else { continue }
                let altitude = s[i].elevationM - island.elevationShift
                guard stretch.altitudes.contains(altitude) else { continue }
                // The Koppenberg's farms stand back across their fields, one side then the other.
                let farm = island.id == "koppenberg"
                if farm, (count % 2 == 0) == (side > 0) { continue }
                let heading = atan2(b.y - a.y, b.x - a.x)
                let back = hw + (farm ? 22 : 3.5) + Double(pick % 5) * 0.6 + Double(size.x)
                let x = s[i].x + sin(heading) * back * side, y = s[i].y - cos(heading) * back * side
                guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size,
                      stretch.forced || island.cover(x: x, y: y) == .village,
                      let ground = plot(x: x, y: y, heading: heading, size: size, clear: hw + 1.5, map: map,
                                        step: house == .passHotel ? 7 : 4.5) else { continue }
                let turn = Float(heading + side * .pi / 2)
                out.place(.climbHouse, variant: house.rawValue, climbHouses[house.rawValue], transform: place(x, y, ground, turn: turn, scale: 1))
                if island.id == "ventoux-bedoin", count % 2 == 0 { planeTree(s, i, side: side, hw: hw, map: map, into: &out) }
            }
        }
    }

    // The ground a house would stand on, if its footprint is clear of every road and its corners within `step` metres
    // of each other (a pass hotel's stone storey is built into the slope): the lowest corner.
    // swiftlint:disable:next function_parameter_count
    private static func plot(x: Double, y: Double, heading: Double, size: SIMD3<Float>, clear: Double, map: WorldMap,
                             step: Double = 4.5) -> Double? {
        let along = (cos(heading), sin(heading)), across = (sin(heading), -cos(heading))
        var heights: [Double] = []
        for (u, v) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1), (0, 0)] {
            let px = x + along.0 * u * Double(size.z) + across.0 * v * Double(size.x)
            let py = y + along.1 * u * Double(size.z) + across.1 * v * Double(size.x)
            guard let hit = map.nearestRoad(x: px, y: py), hit.distanceM > clear, map.terrain(x: px, y: py) > 2 else { return nil }
            heights.append(map.height(x: px, y: py))
        }
        guard let low = heights.min(), let high = heights.max(), high - low < step else { return nil }
        return low - 0.2
    }

    /// Hotels round the Stelvio's saddle past the top, where the real pass runs on down to Bormio, either side of the way on.
    private static func passHotels(_ island: ClimbIsland, road: Road, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let s = road.samples, top = s[s.count - 1], before = s[s.count - 6], heading = atan2(top.y - before.y, top.x - before.x)
        let hotel = ClimbHouse.passHotel, size = hotel.size
        for k in 0..<4 {
            let side = k % 2 == 0 ? 1.0 : -1.0, along = 30 + Double(k / 2) * 34, gap = 15 + Double(k % 3) * 2
            let x = top.x + cos(heading) * along + sin(heading) * gap * side, y = top.y + sin(heading) * along - cos(heading) * gap * side
            guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size,
                  let ground = plot(x: x, y: y, heading: heading, size: size, clear: road.halfWidth + 1.5, map: map, step: 9) else { continue }
            out.place(.climbHouse, variant: hotel.rawValue, climbHouses[hotel.rawValue],
                      transform: place(x, y, ground, turn: Float(heading + side * .pi / 2), scale: 1))
        }
    }

    /// A plane tree between the house and the road, as they shade Provençal village streets.
    private static func planeTree(_ s: [RoadSample], _ i: Int, side: Double, hw: Double, map: WorldMap, into out: inout SceneryMeshes) { // swiftlint:disable:this function_parameter_count line_length
        let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)], heading = atan2(b.y - a.y, b.x - a.x)
        let x = s[i].x + sin(heading) * (hw + 2.4) * side, y = s[i].y - cos(heading) * (hw + 2.4) * side
        out.place(.broadleaf, variant: 1, broadleaf[1], transform: place(x, y, map.height(x: x, y: y) - 0.3, turn: Float(i), scale: 1.55))
    }

    /// Each one-off by the sample it stands at and how far off the road's centre: Bédoin's café terrace, the Alpe's
    /// chapel at the sixteenth hairpin and the Stelvio's pass sign. The chapel's offset is signed: it stands out on the
    /// bend's outside, as La Garde's church does.
    private static func oneOffs(_ island: ClimbIsland, road: Road) -> [(feature: ClimbFeature, at: (i: Int, offset: Double))] {
        let s = road.samples, hw = road.halfWidth
        var spots: [(feature: ClimbFeature, at: (i: Int, offset: Double))] = []
        switch island.id {
        case "ventoux-bedoin": spots.append((.terrace, (14, hw + 4.5)))
        case "alpe-dhuez":
            if let bend = island.numberedHairpins(on: road).first(where: { $0.number == 16 }) {
                spots.append((.chapel, (bend.hairpin.index, bend.hairpin.turn * (hw + 13))))
            }
        case "stelvio-prato": spots.append((.passSign, (s.count - 4, hw + 3)))
        default: break
        }
        return spots
    }

    private static func climbFeatures(_ island: ClimbIsland, road: Road, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let s = road.samples
        for (feature, (i, offset)) in oneOffs(island, road: road) where s.indices.contains(i) {
            let p = s[i]
            guard p.x >= key.minX, p.x < key.minX + key.size, p.y >= key.minY, p.y < key.minY + key.size else { continue }
            // On whichever side the ground lies nearest the road's height and doesn't rise behind to bury it, down onto it.
            let sides = [1.0, -1.0].map { side -> (face: simd_float4x4, step: Double) in
                let face = facingRiders(s, i, offset: side * offset), behind = facingRiders(s, i, offset: side * (offset + 6))
                let ground = map.height(x: Double(face.columns.3.x), y: -Double(face.columns.3.z))
                let back = map.height(x: Double(behind.columns.3.x), y: -Double(behind.columns.3.z))
                return (face, abs(ground - p.elevationM) + max(0, back - p.elevationM - 1) * 3)
            }
            guard var face = feature == .chapel ? facingRiders(s, i, offset: offset) : sides.min(by: { $0.step < $1.step })?.face
            else { continue }
            if feature == .chapel {
                // On its own terrace at the road's height, its stone base built down to the slope.
                face.columns.3.y = Float(p.elevationM - 0.2)
            } else if feature != .passSign {
                face.columns.3.y = Float(map.height(x: Double(face.columns.3.x), y: -Double(face.columns.3.z)) - 0.3)
            }
            out.place(.climbFeature, variant: feature.rawValue, climbFeatures[feature.rawValue], transform: face)
            if feature == .passSign {
                let top = s[s.count - 1].elevationM - island.elevationShift
                placeGlyphs(String(Int(top.rounded())), centre: passSignFace.centre, height: passSignFace.height, face: face, into: &out)
            }
        }
    }
}
