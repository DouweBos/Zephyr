// Ride/World/ClimbHouseModels.swift
// Zephyr
//
// The classic climbs' own buildings: Bédoin's stone houses under low clay roofs, the Alps' chalets and the ski
// station's apartment blocks, the Stelvio's pass hotels, and Flanders' long brick farmhouses and barns. Built along x
// (width) and z (length, the ridge), ground at y = 0, the front (+x side) toward the road.

import simd
import ZephyrKit

nonisolated extension Scenery {
    enum ClimbHouse: Int, CaseIterable, Sendable {
        case stoneHouse, tallStoneHouse, plasterHouse, chalet, apartments, passHotel, farmhouse, barn

        /// Half its width across the road, its height to the eaves and half its length along the road, metres.
        var size: SIMD3<Float> {
            switch self {
            case .stoneHouse: [3.5, 6, 5]
            case .tallStoneHouse: [3, 8.6, 6]
            case .plasterHouse: [3.75, 5.8, 4.5]
            case .chalet: [5, 6, 6.5]
            case .apartments: [7, 17, 16]
            case .passHotel: [6, 11.5, 11]
            case .farmhouse: [3.5, 3.2, 9]
            case .barn: [5, 4.5, 8]
            }
        }

        var pitch: Float {
            switch self {
            case .stoneHouse, .tallStoneHouse, .plasterHouse: 0.32
            case .chalet: 0.48
            case .apartments: 0.3
            case .passHotel: 0.36
            case .farmhouse: 0.85
            case .barn: 0.9
            }
        }
    }

    static let climbHouses: [SceneryMeshes] = ClimbHouse.allCases.map(climbHouse)
    /// Each as a block under its roof, for the far tiles.
    static let farClimbHouses: [SceneryMeshes] = ClimbHouse.allCases.map { house in
        var out = SceneryMeshes()
        let s = house.size
        out.wall.append(.box([0, s.y / 2 - 0.5, 0], size: [s.x * 2, s.y + 1, s.z * 2]))
        out.roof.append(WorldMesh.roof([0, s.y, 0], width: s.x * 2, length: s.z * 2, rise: s.x * 2 * house.pitch))
        return out
    }

    private static func climbHouse(_ house: ClimbHouse) -> SceneryMeshes {
        let s = house.size
        switch house {
        case .stoneHouse, .tallStoneHouse:
            return Self.house(HouseStyle(width: s.x * 2, length: s.z * 2, height: s.y, pitch: house.pitch, shutters: true, finish: .stone))
        case .plasterHouse:
            return Self.house(HouseStyle(width: s.x * 2, length: s.z * 2, height: s.y, pitch: house.pitch, shutters: true))
        case .farmhouse, .barn:
            return Self.house(HouseStyle(width: s.x * 2, length: s.z * 2, height: s.y, pitch: house.pitch, finish: .brick))
        case .chalet: return chalet(s)
        case .apartments: return block(s, storeys: 6, stoneBase: false)
        case .passHotel: return block(s, storeys: 4, stoneBase: true)
        }
    }

    /// A stone ground floor, a timber storey and gable over it, a balcony along the front, a broad roof.
    private static func chalet(_ s: SIMD3<Float>) -> SceneryMeshes {
        var out = SceneryMeshes()
        let w = s.x * 2, l = s.z * 2, rise = w * 0.48
        out.rock.append(.box([0, 0.9, 0], size: [w, 3.8, l]))
        out.trunk.append(.box([0, 4.4, 0], size: [w - 0.1, 3.2, l - 0.1]))
        for end: Float in [-1, 1] { out.trunk.append(gableEnd(z: end * (l / 2 - 0.05), width: w - 0.1, base: 6, rise: rise - 0.2)) }
        out.roof.append(.tiledRoof([0, 6, 0], width: w + 1.6, length: l + 1.6, rise: rise + 0.4))
        balcony(&out, x: w / 2, y: 3.15, length: l - 1.2)
        let front = Facade(origin: [w / 2, 0, 0], normal: [1, 0, 0], right: [0, 0, -1])
        door(&out, front, along: -l * 0.3)
        for along in stride(from: -l / 2 + 2, through: l / 2 - 1.5, by: 2.6) where abs(along + l * 0.3) > 1 {
            window(&out, front, along: along, y: 1.5, size: [0.9, 1.1], shutters: true)
        }
        for along in stride(from: -l / 2 + 1.8, through: l / 2 - 1.5, by: 2.4) {
            window(&out, front, along: along, y: 4.6, size: [1.0, 1.4], shutters: true)
        }
        return out
    }

    /// A block of `storeys`: a window and a balcony in every bay of its long sides, a low roof, optionally stone below.
    private static func block(_ s: SIMD3<Float>, storeys: Int, stoneBase: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        let w = s.x * 2, l = s.z * 2, h = s.y, storey = h / Float(storeys)
        out.wall.append(.box([0, h / 2 - 0.5, 0], size: [w, h + 1, l]))
        if stoneBase { out.rock.append(.box([0, storey / 2 - 0.4, 0], size: [w + 0.1, storey + 0.8, l + 0.1])) }
        let rise = w * 0.3
        out.roof.append(.tiledRoof([0, h, 0], width: w + 0.6, length: l + 0.6, rise: rise))
        for end: Float in [-1, 1] { out.wall.append(gableEnd(z: end * l / 2, width: w, base: h, rise: rise - 0.14)) }
        let bays = Int(l / 3.2)
        for side: Float in [-1, 1] {
            let face = Facade(origin: [side * w / 2, 0, 0], normal: [side, 0, 0], right: [0, 0, -side])
            for bay in 0..<bays {
                let along = (Float(bay) + 0.5) / Float(bays) * l - l / 2
                for floor in 0..<storeys {
                    let y = Float(floor) * storey + storey * 0.48
                    if floor == 0, side > 0, bay == bays / 2 { door(&out, face, along: along); continue }
                    window(&out, face, along: along, y: y, size: [1.4, 1.5], shutters: stoneBase)
                }
            }
            // Balconies run the length of each upper storey.
            for floor in 1..<storeys { balcony(&out, x: side * w / 2, y: Float(floor) * storey - 0.1, length: l - 1, facing: side) }
        }
        return out
    }

    /// A timber balcony off a wall at `x`: its floor and a slatted rail.
    private static func balcony(_ out: inout SceneryMeshes, x: Float, y: Float, length: Float, facing: Float = 1) {
        let depth: Float = 1.2, outer = x + facing * depth
        out.trunk.append(.box([x + facing * depth / 2, y, 0], size: [depth, 0.16, length]))
        out.trunk.append(.box([outer, y + 1.0, 0], size: [0.08, 0.1, length]))
        out.trunk.append(.box([outer, y + 0.5, 0], size: [0.04, 0.8, length - 0.1]))
    }

    /// A triangle of wall under a roof's end, facing ±z.
    static func gableEnd(z: Float, width: Float, base: Float, rise: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let n = SIMD3<Float>(0, 0, z > 0 ? 1 : -1)
        let ids = [SIMD3(-width / 2, base, z), SIMD3(width / 2, base, z), SIMD3(0, base + rise, z)].map { mesh.vertex($0, n) }
        if z > 0 { mesh.triangle(ids[0], ids[1], ids[2]) } else { mesh.triangle(ids[0], ids[2], ids[1]) }
        return mesh
    }
}
