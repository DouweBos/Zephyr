// Ride/World/Scenery.swift
// Zephyr
//
// What grows and stands on the island: broadleaf woods, conifers up the mountain, poplars along polder roads, rocks,
// villages round the junctions and a few landmarks. Placed per tile from its coordinates, so it's the same every ride.

import Foundation
import simd
import ZephyrKit

/// What a placed piece of scenery is, so another renderer can draw its own model in its place.
nonisolated enum SceneryKind: UInt8, Sendable, CaseIterable {
    case broadleaf, shrub, conifer, poplar, rock, house, windmill, lighthouse, lampPost, stoneWall, railing
    case kmMarker, hairpinSign, summitTower, pier, deck, pylon, cable
    case belfry, chapel, beacon, fort, refuge, marketHall, sprintBanner, climbBanner, boat, farHouse
    case segmentBoard, startLine, finishLine, quay, parapet, snowPole, vineBlock, tussock, pool
    case fan, cow, sheep, sailboat, flag, bunting, sails, horse
    /// A sign's glyph, 0 to 9 then "%" (Scenery.digits).
    case digit
    /// The classic climbs' houses (Scenery.ClimbHouse), near and far, their one-offs and the Stelvio's snow banks.
    case climbHouse, farClimbHouse, climbFeature, snowBank
    /// The Stelvio glaciers' broken ice (Scenery.seracs).
    case serac
}

nonisolated struct SceneryInstance: Sendable {
    let kind: SceneryKind
    let variant: UInt8
    let transform: simd_float4x4
}

/// A tile's scenery, one mesh per material, and where each model stands.
nonisolated struct SceneryMeshes: Sendable {
    var foliage = WorldMesh()
    var leaves = WorldMesh()
    var needles = WorldMesh()
    var conifer = WorldMesh()
    var trunk = WorldMesh()
    var rock = WorldMesh()
    var wall = WorldMesh()
    var iron = WorldMesh()
    var roof = WorldMesh()
    var glass = WorldMesh()
    /// Painted signs and road markings: white, sprint green and climb red.
    var paint = WorldMesh()
    var sprintPaint = WorldMesh()
    var climbPaint = WorldMesh()
    var instances: [SceneryInstance] = []

    var triangleCount: Int {
        [foliage, leaves, needles, conifer, trunk, rock, wall, iron, roof, glass, paint, sprintPaint, climbPaint]
            .reduce(0) { $0 + $1.triangleCount }
    }

    mutating func append(_ other: SceneryMeshes, transform: simd_float4x4) {
        foliage.append(other.foliage, transform: transform)
        leaves.append(other.leaves, transform: transform)
        needles.append(other.needles, transform: transform)
        conifer.append(other.conifer, transform: transform)
        trunk.append(other.trunk, transform: transform)
        rock.append(other.rock, transform: transform)
        wall.append(other.wall, transform: transform)
        iron.append(other.iron, transform: transform)
        roof.append(other.roof, transform: transform)
        glass.append(other.glass, transform: transform)
        paint.append(other.paint, transform: transform)
        sprintPaint.append(other.sprintPaint, transform: transform)
        climbPaint.append(other.climbPaint, transform: transform)
    }

    /// A model placed in the world: its meshes merged in, and the placement recorded.
    mutating func place(_ kind: SceneryKind, variant: Int = 0, _ model: SceneryMeshes, transform: simd_float4x4) {
        let walls = wall.positions.count
        append(model, transform: transform)
        if kind == .house || kind == .farHouse {
            // uv.y 1 marks a limewashed front, uv.x picks its wash; the plaster shader reads walls by world position.
            let wash = SIMD2(Float(Self.facade(transform)), 1)
            for i in walls..<wall.uvs.count { wall.uvs[i] = wash }
        }
        instances.append(SceneryInstance(kind: kind, variant: UInt8(variant), transform: transform))
    }

    /// Which of Zephyr World's limewashes a house wears (look.gd's FACADES), by where it stands.
    static func facade(_ transform: simd_float4x4) -> Int {
        abs(Int(transform.columns.3.x * 0.37) * 31 + Int(transform.columns.3.z * 0.29) * 17) % 8
    }

    /// The parts by name, for renderers that take them one at a time.
    var parts: [(name: String, mesh: WorldMesh)] {
        [("foliage", foliage), ("leaves", leaves), ("needles", needles), ("conifer", conifer), ("trunk", trunk),
         ("rock", rock), ("wall", wall), ("iron", iron), ("roof", roof), ("glass", glass), ("paint", paint),
         ("sprintPaint", sprintPaint), ("climbPaint", climbPaint)]
    }
}

nonisolated enum Scenery {
    /// A model Zephyr World draws from its modelled files (world/assets/models, decision 112): placed, never sent.
    static let modelled = SceneryMeshes()

    // MARK: Placement

    static func scatter(_ key: TileKey, map: WorldMap) -> SceneryMeshes {
        var out = SceneryMeshes()
        var rng = SeededRandom(seed: UInt64(bitPattern: Int64(key.x &* 73_856_093 ^ key.y &* 19_349_663)) &+ 0x5EED)
        let near = key.level == 0
        let ground = near ? DrawnGround(map: map, minX: key.minX, minY: key.minY, size: key.size) : nil
        let cell = 10.0
        let count = Int(key.size / cell)
        for j in 0..<count {
            for i in 0..<count {
                let x = key.minX + (Double(i) + Double.random(in: 0.1...0.9, using: &rng)) * cell
                let y = key.minY + (Double(j) + Double.random(in: 0.1...0.9, using: &rng)) * cell
                let roll = Double.random(in: 0..<1, using: &rng), pick = Double.random(in: 0..<1, using: &rng)
                let scale = Float.random(in: 0.6...1.45, using: &rng), turn = Float.random(in: 0..<(2 * .pi), using: &rng)
                guard let item = choose(x: x, y: y, roll: roll, pick: pick, map: map),
                      item.clearsRoad(x: x, y: y, scale: scale, map: map) else { continue }
                let h = (ground?.sample(x, y).height ?? map.height(x: x, y: y)) - 0.35
                let prototype = switch detail(key, x: x, y: y, map: map) {
                case .full: item.near
                case .mid: item.mid ?? item.near
                case .far: item.far
                }
                let transform = place(x, y, h, turn: turn, scale: scale * item.scale)
                out.place(item.kind, variant: item.variant, prototype, transform: transform)
            }
        }
        villages(key, map: map, rng: &rng, into: &out)
        if key.level <= 1 {
            streetFurniture(key, map: map, into: &out)
            boardwalkRails(key, map: map, into: &out)
            quays(key, map: map, into: &out)
            roadEdges(key, map: map, into: &out)
            regions(key, map: map, into: &out)
        }
        landmarks(key, map: map, into: &out)
        life(key, map: map, ground: ground, into: &out)
        climbFurniture(key, map: map, into: &out)
        bridges(key, map: map, into: &out)
        aeoliaBridges(key, map: map, into: &out)
        return out
    }

    /// Nothing grows nearer the centre line than this, as beside a main road: half a metre off a lane's edge.
    static let clearM = 7.5

    struct Choice {
        let kind: SceneryKind
        var variant = 0
        let near: SceneryMeshes
        let far: SceneryMeshes
        var scale: Float = 1
        /// Its lighter model for the nearest tiles away from the roads.
        var mid: SceneryMeshes?

        /// How far a shrub or rock spreads from where it stands at scale 1, metres; trees' crowns may overhang the road.
        var spreadM: Double {
            switch kind {
            case .shrub: 1.6
            case .rock: Scenery.rockSpreadM(variant)
            default: 0
            }
        }

        /// Whether, at `scale`, it stays off the road and its verge (`clearM`, as beside a main road), and a shrub off the
        /// inside verge of a tight bend, where the chase camera looks across it.
        func clearsRoad(x: Double, y: Double, scale: Float, map: WorldMap) -> Bool {
            guard spreadM > 0, let road = map.nearestRoad(x: x, y: y) else { return true }
            let reach = road.roadsideM - spreadM * Double(scale * self.scale)
            if kind == .shrub, reach < Scenery.clearM + 5, Scenery.insideBend(road, x: x, y: y, map: map) { return false }
            return reach > Scenery.clearM
        }

        static func broadleaf(_ v: Int) -> Choice {
            Choice(kind: .broadleaf, variant: v, near: Scenery.broadleaf[v], far: broadleafFar, mid: broadleafMid[v])
        }
        static func conifer(_ v: Int) -> Choice { Choice(kind: .conifer, variant: v, near: conifers[v], far: coniferFar, mid: conifersMid[v]) }
        static func shrub(_ v: Int) -> Choice { Choice(kind: .shrub, variant: v, near: shrubs[v], far: SceneryMeshes(), mid: shrubsMid[v]) }
        static func rock(_ v: Int, scale: Float = 1) -> Choice {
            Choice(kind: .rock, variant: v, near: rocks[v], far: rocksFar[v], scale: scale, mid: rocksFar[v])
        }
    }

    /// What, if anything, grows at a spot: woods where the forest is, poplars along polder roads, rocks on steep ground.
    static func choose(x: Double, y: Double, roll: Double, pick: Double, map: WorldMap) -> Choice? {
        let road = map.nearestRoad(x: x, y: y)
        let roadside = road?.roadsideM ?? 999
        guard roadside > clearM, !inGlade(x: x, y: y) else { return nil }
        let h = map.terrain(x: x, y: y)
        // Dunes, marsh, heath, vines and hedged fields are placed in their own patterns (RegionScenery).
        // The lakeshore is open grazing, so the water shows from its road: a lone tree now and then.
        guard h > 3.5, !regionClaims(x: x, y: y, h: h),
              roll < 0.004 || IslandTerrain.lakeDistance(x: x, y: y, beyond: 200) >= LandCover.shoreM else { return nil }
        if let island = map.island(x: x, y: y) {
            return chooseOnIsland(island, x: x, y: y, h: h, roll: roll, pick: pick, slope: slopeAt(x: x, y: y, h: h, map: map),
                                  roadside: roadside)
        }
        let polder = IslandTerrain.polder(x: x, y: y)
        if polder > 0.5 {
            // Poplars in rows along the roads, every other cell.
            if roadside > 10, roadside < 13.5, roll < 0.55 { return Choice(kind: .poplar, near: poplar, far: poplarFar, mid: poplarMid) }
            // Tree lines along every fourth ditch between the parcels, and the odd tree out in the fields.
            let ditch = (x / 70).rounded()
            if abs(x - ditch * 70) < 5, Int(ditch) % 4 == 0, roll < 0.6 { return .broadleaf(Int(pick * 997) % 3) }
            return roll < 0.01 ? .broadleaf(Int(pick * 3)) : nil
        }
        let slope = slopeAt(x: x, y: y, h: h, map: map)
        if slope > 0.5 || h > 1150 {
            return roll < 0.06 ? .rock(Int(pick * 3), scale: 1.6) : nil
        }
        // Clumps and clearings rather than an even spread, and hedges that come and go along the road.
        let clump = Noise.fbm(x * 0.006, y * 0.006, octaves: 3, seed: 19)
        let patch = Noise.fbm(x * 0.02, y * 0.02, octaves: 2, seed: 23)
        if roadside < 24, patch > 0.56, roll < 0.3 { return .shrub(Int(pick * 997) % shrubs.count) }
        let forest = IslandTerrain.forest(x: x, y: y, elevationM: h) * (0.35 + 1.1 * smoothstep(0.25, 0.6, clump))
        let hedgerow = roadside > 9 && roadside < 13 && patch > 0.48 ? 0.2 : 0
        guard roll < forest * 0.8 + 0.022 + hedgerow else {
            return roll > 0.995 && slope > 0.2 ? .rock(Int(pick * 3)) : nil
        }
        let coniferShare = smoothstep(350, 700, h)
        if pick < coniferShare { return .conifer(Int(pick * 997) % 2) }
        return .broadleaf(Int(pick * 997) % 3)
    }

    /// Full trees, every leaf card, stand within this of a road: the rider is always on one, so anything further is at
    /// least this far from the camera and draws from its lighter model.
    /// Every leaf within `fullReach` of a road, lighter models to `midReach`, and the lightest past that and in level 1.
    static let fullReach = 40.0, midReach = 100.0

    /// How much detail planting gets at a spot: the rider is always on a road, so distance from one stands in for distance
    /// from the camera inside a tile that never changes.
    enum Detail { case full, mid, far }

    static func detail(_ key: TileKey, x: Double, y: Double, map: WorldMap) -> Detail {
        guard key.level == 0 else { return .far }
        let roadside = map.nearestRoad(x: x, y: y)?.roadsideM ?? .infinity
        return roadside < fullReach ? .full : roadside < midReach ? .mid : .far
    }

    /// On a landmark's ground, kept clear of houses.
    static func nearLandmark(x: Double, y: Double) -> Bool {
        Landmark.aeolia.contains { $0.kind.footprintM > 0 && abs($0.x - x) < $0.kind.footprintM + 9 && abs($0.y - y) < $0.kind.footprintM + 9 }
    }

    /// In the glade round a landmark, kept clear of trees so it can be seen from the road; the lighthouse's headland is
    /// open turf and rock out to its cliff.
    static func inGlade(x: Double, y: Double) -> Bool {
        Landmark.aeolia.contains {
            $0.kind.footprintM > 0 && hypot($0.x - x, $0.y - y) < ($0.kind == .lighthouse ? 75 : $0.kind.footprintM * 2 + 25)
        }
    }

    static func slopeAt(x: Double, y: Double, h: Double, map: WorldMap) -> Double {
        let dx = map.terrain(x: x + 6, y: y) - h, dy = map.terrain(x: x, y: y + 6) - h
        return hypot(dx, dy) / 6
    }

    static func place(_ x: Double, _ y: Double, _ h: Double, turn: Float, scale: Float) -> simd_float4x4 {
        var m = simd_float4x4(simd_quatf(angle: turn, axis: [0, 1, 0]))
        m.columns.0 *= scale
        m.columns.1 *= scale
        m.columns.2 *= scale
        m.columns.3 = SIMD4(Float(x), Float(h), Float(-y), 1)
        return m
    }

    /// Houses here and there along the roads round the towns, side-on to the road; the cores are terraced instead.
    static func villages(_ key: TileKey, map: WorldMap, rng: inout SeededRandom, into out: inout SceneryMeshes) {
        let cell = 34.0, count = Int(key.size / cell)
        for j in 0..<count {
            for i in 0..<count {
                let x = key.minX + (Double(i) + 0.5) * cell, y = key.minY + (Double(j) + 0.5) * cell
                let roll = Double.random(in: 0..<1, using: &rng), pick = Int.random(in: 0..<997, using: &rng)
                guard roll < 0.5, let road = map.nearestRoad(x: x, y: y), road.roadsideM > 14, road.roadsideM < 24 else { continue }
                let town = settlement(x: x, y: y)
                // The climb islands build their own (ClimbVillages).
                guard town != nil, !inTownCore(x: x, y: y) else { continue }
                let h = map.terrain(x: x, y: y)
                guard h > 1.5, slopeAt(x: x, y: y, h: h, map: map) < 0.18, !nearLandmark(x: x, y: y), !onTheShore(x: x, y: y, map: map)
                else { continue }
                let variant = scatteredHouse(town?.kind ?? .village, pick: pick)
                let transform = place(x, y, map.height(x: x, y: y) - 0.3, turn: Float(road.heading) + .pi / 2, scale: 1)
                out.place(.house, variant: variant, key.level > 0 ? farHouses[variant] : houses[variant], transform: transform)
            }
        }
        terraces(key, map: map, into: &out)
        climbVillages(key, map: map, into: &out)
    }

    /// Within 45 m of the sea: the beach and the dune foot, where nobody builds a house.
    static func onTheShore(x: Double, y: Double, map: WorldMap) -> Bool {
        [(45.0, 0.0), (-45, 0), (0, 45), (0, -45), (32, 32), (-32, 32), (32, -32), (-32, -32)].contains { d in
            map.terrain(x: x + d.0, y: y + d.1) < IslandTerrain.seaLevel + 0.4
        }
    }

    /// Lamp posts and low stone walls along the village roads, on alternate sides, so the streets read as streets.
    static func streetFurniture(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for road in map.roads {
            let s = road.samples
            for i in stride(from: 1, to: s.count - 1, by: 3) {
                let a = s[i], b = s[i + 1]
                guard a.x >= key.minX, a.x < key.minX + key.size, a.y >= key.minY, a.y < key.minY + key.size, a.elevationM > 1.5,
                      settlements.contains(where: { hypot($0.x - a.x, $0.y - a.y) < min(380, $0.spreadM) && hypot($0.x - a.x, $0.y - a.y) > 30 })
                else { continue }
                let heading = Float(atan2(b.y - a.y, b.x - a.x))
                // Lanes have no footpath: the posts and walls stand closer in.
                let hw = Float(road.halfWidth(at: Double(i) * Route.spacing)), lane = hw < 4
                let side: Float = (i / 3) % 2 == 0 ? 1 : -1
                // Right of the heading, in world x/-z.
                let right = SIMD3(sin(heading), 0, cos(heading)) * side
                let base = SIMD3(Float(a.x), Float(a.elevationM), Float(-a.y))
                let turn = heading + side * .pi / 2
                var post = place(0, 0, 0, turn: turn, scale: 1)
                post.columns.3 = SIMD4(base + right * (hw + (lane ? 1.1 : 2.55)), 1)
                out.place(.lampPost, modelled, transform: post)
                // Walls line the lanes out of town; in the core the houses front the street.
                guard !inTownCore(x: a.x, y: a.y) else { continue }
                var wall = place(0, 0, 0, turn: heading, scale: 1)
                wall.columns.3 = SIMD4(base - right * (hw + (lane ? 1.9 : 3.3)), 1)
                out.place(.stoneWall, stoneWall, transform: wall)
            }
        }
    }

    /// Posts and rails down both sides of the boardwalk, a 5 m bay at a time.
    static func boardwalkRails(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for road in map.roads {
            for stretch in road.surfaces where stretch.surface == .boardwalk {
                for metres in stride(from: stretch.startM + 2.5, to: stretch.endM - 2.5, by: 5) {
                    let i = min(road.samples.count - 2, Int(metres / Route.spacing)), t = metres / Route.spacing - Double(i)
                    let a = road.samples[i], b = road.samples[i + 1]
                    let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                    guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size else { continue }
                    let heading = Float(atan2(b.y - a.y, b.x - a.x))
                    let right = SIMD3(sin(heading), 0, cos(heading)) * Float(RoadProfile.boardwalkEdge)
                    let base = SIMD3(Float(x), Float(a.elevationM + (b.elevationM - a.elevationM) * t), Float(-y))
                    for side: Float in [1, -1] {
                        var rail = place(0, 0, 0, turn: heading, scale: 1)
                        rail.columns.3 = SIMD4(base + right * side, 1)
                        out.place(.railing, railing, transform: rail)
                    }
                }
            }
        }
    }

    /// The landmarks ZephyrKit places: mills, lighthouse, belfry, chapel, beacon, fort, refuge, market hall, the arches
    /// over the sprint and the climbs, and boats moored in the harbours.
    static func landmarks(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for mark in Landmark.aeolia where mark.x >= key.minX && mark.x < key.minX + key.size
            && mark.y >= key.minY && mark.y < key.minY + key.size {
            guard let model = landmarkModels[mark.kind] else { continue }
            let variant = min(model.variants.count - 1, landmarkVariant(mark))
            let h = mark.kind == .boat ? IslandTerrain.seaLevel : map.height(x: mark.x, y: mark.y) - (mark.kind.spansRoad ? 0 : 0.3)
            let transform = place(mark.x, mark.y, h, turn: Float(mark.heading), scale: 1)
            out.place(model.kind, variant: variant, model.variants[variant], transform: transform)
            if mark.kind == .kilometreBoard { kilometreNumbers(mark, transform, into: &out) }
            if mark.kind == .lighthouse { headlandRocks(mark, map: map, into: &out) }
        }
    }

    /// Granite breaking through the turf round the lighthouse and down its cliff to boulders in the surf at the foot.
    static func headlandRocks(_ mark: Landmark, map: WorldMap, into out: inout SceneryMeshes) {
        var rng = SeededRandom(seed: 0x11_6407)
        for k in 0..<70 {
            let angle = Double.random(in: 0..<(2 * .pi), using: &rng)
            // A few close round the tower's foot, the rest strewn seaward down the slope.
            let r = k < 10 ? Double.random(in: 5...12, using: &rng) : Double.random(in: 10...140, using: &rng)
            let x = mark.x + cos(angle) * r, y = mark.y + sin(angle) * r, h = map.height(x: x, y: y)
            let fall = hypot(map.height(x: x + 4, y: y) - map.height(x: x - 4, y: y), map.height(x: x, y: y + 4) - map.height(x: x, y: y - 4)) / 8
            // Outcrops where the ground breaks away and on the cliff top, boulders at the waterline; none out at sea.
            guard h > -0.8, k < 10 || fall > 0.35 || h < 3, (map.nearestRoad(x: x, y: y)?.roadsideM ?? 99) > 10 else { continue }
            let v = k % rocks.count, size = Float.random(in: h < 3 ? 1.2...3.2 : 1.0...2.6, using: &rng)
            var m = place(x, y, h - Double(size) * 0.35, turn: Float(angle * 3), scale: size)
            m.columns.1 *= Float.random(in: 0.6...1.1, using: &rng)
            out.place(.rock, variant: v, rocks[v], transform: m)
        }
    }

    static let landmarkModels: [Landmark.Kind: (kind: SceneryKind, variants: [SceneryMeshes])] = [
        .windmill: (.windmill, [modelled]), .lighthouse: (.lighthouse, [modelled]), .belfry: (.belfry, [modelled]),
        .chapel: (.chapel, [modelled]), .beacon: (.beacon, [beacon]), .fort: (.fort, [fort]), .refuge: (.refuge, [refuge]),
        .marketHall: (.marketHall, [marketHall]), .sprintBanner: (.sprintBanner, sprintBanners),
        .climbBanner: (.climbBanner, climbBanners), .boat: (.boat, [boat]),
        .segmentBoard: (.segmentBoard, segmentBoards), .startLine: (.startLine, startLines), .finishLine: (.finishLine, finishLines),
        .kilometreBoard: (.kmMarker, [kilometreStone])
    ]

    /// Banners and lines by the road's width (main road, lane, track); boards by the distance they read.
    static func landmarkVariant(_ mark: Landmark) -> Int {
        switch mark.kind {
        case .segmentBoard: Landmark.boardMetres.firstIndex(of: mark.metresToGo) ?? 0
        case .startLine, .finishLine: lineSpans.indices.min { abs(lineSpans[$0] - Float(mark.spanM)) < abs(lineSpans[$1] - Float(mark.spanM)) } ?? 0
        default: mark.spanM > 0 && mark.spanM < 4 ? 1 : 0
        }
    }
}
