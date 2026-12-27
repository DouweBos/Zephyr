// Ride/World/LandmarkModels.swift
// Zephyr
//
// The landmarks' models: the belfry church, the hilltop chapel, the beacon tower, the fort, the col refuge, the market
// hall, the arches over the sprint and the climbs, and the fishing boats. Built along x, front (toward the road) at -z.

import simd
import ZephyrKit

nonisolated extension Scenery {
    static let belfry = makeBelfry()
    static let chapel = makeChapel()
    static let beacon = makeBeacon()
    static let fort = makeFort()
    static let refuge = makeRefuge()
    static let marketHall = makeMarketHall()
    /// Over a main road and over a lane.
    static let sprintBanners = [banner(span: 4.6, sprint: true), banner(span: 3.0, sprint: true)]
    static let climbBanners = [banner(span: 4.6, sprint: false), banner(span: 3.0, sprint: false)]
    static let boat = makeBoat()

    /// A pitched roof with its ridge along x.
    static func roofAlongX(_ center: SIMD3<Float>, width: Float, length: Float, rise: Float) -> WorldMesh {
        WorldMesh.tiledRoof(.zero, width: width, length: length, rise: rise)
            .transformed(simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0])), offset: center)
    }

    /// A square pyramid, `base` wide, from `y` up to `y + height`.
    static func pyramid(_ center: SIMD3<Float>, base: Float, height: Float) -> WorldMesh {
        WorldMesh.loft([.zero, [0, height, 0]], radii: [SIMD2(repeating: base * 0.707), [0.04, 0.04]], sides: 4)
            .transformed(simd_float4x4(simd_quatf(angle: .pi / 4, axis: [0, 1, 0])), offset: center)
    }

    /// A row of merlons round a rectangle's top, `size` wide in x and z, at `y`.
    static func battlements(_ out: inout SceneryMeshes, center: SIMD3<Float>, size: SIMD2<Float>, y: Float) {
        for alongX in [true, false] {
            let along = alongX ? size.x : size.y, across = alongX ? size.y : size.x, count = Int(along / 1.6)
            for k in 0..<count {
                let t = (Float(k) + 0.5) / Float(count) * along - along / 2
                for side: Float in [-1, 1] {
                    let p = alongX ? SIMD3(t, y, side * across / 2) : SIMD3(side * across / 2, y, t)
                    out.rock.append(.box(center + p, size: [0.8, 0.9, 0.8]))
                }
            }
        }
    }

    static func makeBelfry() -> SceneryMeshes {
        var out = SceneryMeshes()
        // The nave, 22 by 10 m, its tower at the +x end.
        out.wall.append(.box([0, 3.75, 0], size: [22, 9.5, 10]))
        out.rock.append(.box([0, -0.4, 0], size: [22.3, 1.8, 10.3]))
        out.roof.append(roofAlongX([0, 8.5, 0], width: 10, length: 22, rise: 5))
        for end: Float in [-1, 1] {
            var gable = WorldMesh()
            let n = SIMD3<Float>(end, 0, 0)
            let ids = [SIMD3<Float>(end * 11, 8.5, -5), [end * 11, 8.5, 5], [end * 11, 13.4, 0]].map { gable.vertex($0, n) }
            if end > 0 { gable.triangle(ids[0], ids[2], ids[1]) } else { gable.triangle(ids[0], ids[1], ids[2]) }
            out.wall.append(gable)
        }
        for side: Float in [-1, 1] {
            let face = Facade(origin: [0, 0, side * 5], normal: [0, 0, side], right: [side, 0, 0])
            for k in 0..<5 {
                let along = (Float(k) - 2) * 3.8
                out.glass.append(face.box(along, 4.6, wide: 1.3, tall: 3.8, deep: 0.06, out: -0.01))
                out.rock.append(face.box(along, 6.65, wide: 1.7, tall: 0.35, deep: 0.25, out: 0.04))
                out.rock.append(face.box(along, 2.55, wide: 1.7, tall: 0.25, deep: 0.3, out: 0.06))
            }
            // Buttresses between the windows.
            for k in 0..<6 { out.rock.append(face.box((Float(k) - 2.5) * 3.8, 2.6, wide: 0.7, tall: 5.6, deep: 0.9, out: 0.4)) }
        }
        // A round apse at the -x end.
        out.wall.append(.loft([[-11, -0.5, 0], [-11, 7, 0]], radii: [[4.2, 4.2], [4.2, 4.2]], sides: 14))
        out.roof.append(.loft([[-11, 7, 0], [-11, 10.5, 0]], radii: [[4.6, 4.6], [0.1, 0.1]], sides: 14))
        // The tower: stone, a cornice, a belfry stage of open arches, a lead spire.
        let tower = SIMD3<Float>(13.5, 0, 0)
        out.rock.append(.box(tower + [0, 10.75, 0], size: [6, 23.5, 6]))
        out.rock.append(.box(tower + [0, 22.7, 0], size: [6.8, 0.6, 6.8]))
        for (normal, right) in [(SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 0, -1)), ([-1, 0, 0], [0, 0, 1]),
                                ([0, 0, 1], [1, 0, 0]), ([0, 0, -1], [-1, 0, 0])] {
            let face = Facade(origin: tower + normal * 3, normal: normal, right: right)
            for along: Float in [-1.2, 1.2] { out.iron.append(face.box(along, 19.4, wide: 1.1, tall: 3.2, deep: 0.1, out: 0.01)) }
            out.wall.append(face.box(0, 15.2, wide: 2.0, tall: 2.0, deep: 0.1, out: 0.02))
            out.iron.append(face.box(0, 15.5, wide: 0.08, tall: 0.8, deep: 0.05, out: 0.08))
            out.glass.append(face.box(0, 9.5, wide: 0.7, tall: 2.2, deep: 0.06, out: 0.01))
        }
        out.iron.append(pyramid(tower + [0, 23, 0], base: 6.4, height: 11))
        out.iron.append(.tube(tower + [0, 33.8, 0], tower + [0, 36, 0], radius: 0.06, sides: 6))
        out.iron.append(.box(tower + [0, 35.2, 0], size: [0.9, 0.08, 0.08]))
        let door = Facade(origin: tower + [0, 0, -3], normal: [0, 0, -1], right: [-1, 0, 0])
        Scenery.door(&out, door, along: 0)
        return out
    }

    static func makeChapel() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.wall.append(.box([0, 2, 0], size: [11, 5, 6.5]))
        out.rock.append(.box([0, -0.6, 0], size: [11.3, 2.2, 6.8]))
        out.roof.append(roofAlongX([0, 4.5, 0], width: 6.5, length: 11, rise: 3.2))
        for end: Float in [-1, 1] {
            var gable = WorldMesh()
            let n = SIMD3<Float>(end, 0, 0)
            let ids = [SIMD3<Float>(end * 5.5, 4.5, -3.25), [end * 5.5, 4.5, 3.25], [end * 5.5, 7.6, 0]].map { gable.vertex($0, n) }
            if end > 0 { gable.triangle(ids[0], ids[2], ids[1]) } else { gable.triangle(ids[0], ids[1], ids[2]) }
            out.wall.append(gable)
        }
        for side: Float in [-1, 1] {
            let face = Facade(origin: [0, 0, side * 3.25], normal: [0, 0, side], right: [side, 0, 0])
            for along: Float in [-3, 3] { out.glass.append(face.box(along, 2.4, wide: 0.8, tall: 2.0, deep: 0.06, out: -0.01)) }
        }
        // A bell-cote on the +x gable: two piers, an arch, a bell, a little roof.
        for z: Float in [-0.7, 0.7] { out.rock.append(.box([5.3, 8.4, z], size: [0.5, 1.8, 0.4])) }
        out.rock.append(.box([5.3, 9.45, 0], size: [0.5, 0.35, 1.9]))
        out.iron.append(.loft([[5.3, 9.2, 0], [5.3, 8.4, 0]], radii: [[0.12, 0.12], [0.36, 0.36]], sides: 10))
        out.roof.append(roofAlongX([5.3, 9.65, 0], width: 2.0, length: 0.9, rise: 0.6))
        out.iron.append(.tube([-5.5, 7.6, 0], [-5.5, 9.0, 0], radius: 0.06, sides: 6))
        out.iron.append(.box([-5.5, 8.6, 0], size: [0.08, 0.08, 0.7]))
        let door = Facade(origin: [-5.5, 0, 0], normal: [-1, 0, 0], right: [0, 0, 1])
        Scenery.door(&out, door, along: 0)
        return out
    }

    static func makeBeacon() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.loft([[0, -2, 0], [0, 1, 0], [0, 12.4, 0]], radii: [[3.6, 3.6], [3.3, 3.3], [2.8, 2.8]], sides: 18))
        out.rock.append(.loft([[0, 12.4, 0], [0, 13.2, 0]], radii: [[3.2, 3.2], [3.2, 3.2]], sides: 18))
        for k in 0..<10 {
            let a = Float(k) / 10 * 2 * .pi
            out.rock.append(.box([cos(a) * 2.9, 13.7, sin(a) * 2.9], size: [0.9, 1.0, 0.9]))
        }
        // The brazier on its iron post.
        out.iron.append(.tube([0, 13.2, 0], [0, 15.5, 0], radius: 0.14, sides: 8))
        out.iron.append(.loft([[0, 15.3, 0], [0, 16.3, 0]], radii: [[0.3, 0.3], [0.9, 0.9]], sides: 12))
        for y: Float in [3.5, 7.5] {
            let a = y * 0.7
            out.glass.append(.box([cos(a) * 3.05, y, sin(a) * 3.05], size: [0.35, 1.3, 0.35]))
        }
        let door = Facade(origin: [0, 0, -3.25], normal: [0, 0, -1], right: [-1, 0, 0])
        Scenery.door(&out, door, along: 0)
        return out
    }

    static func makeFort() -> SceneryMeshes {
        var out = SceneryMeshes()
        let half: Float = 18, height: Float = 7
        // Curtain walls, a little battered, round a square court.
        for (center, size) in [(SIMD3<Float>(0, 0, -half), SIMD3<Float>(half * 2, 1, 3)), ([0, 0, half], [half * 2, 1, 3]),
                               ([-half, 0, 0], [3, 1, half * 2]), ([half, 0, 0], [3, 1, half * 2])] {
            out.rock.append(.box(center + [0, height / 2 - 2, 0], size: [size.x, height + 4, size.z]))
            out.rock.append(.box(center + [0, -1.5, 0], size: [size.x + 1.2, 3, size.z + 1.2]))
        }
        battlements(&out, center: [0, height + 0.45, 0], size: [half * 2 + 3, half * 2 + 3], y: 0)
        // Round towers at the corners, higher than the walls, each with its battlements.
        for cx: Float in [-1, 1] {
            for cz: Float in [-1, 1] {
                let c = SIMD3<Float>(cx * half, 0, cz * half)
                out.rock.append(.loft([c + [0, -3, 0], c + [0, height + 2.5, 0]], radii: [[5, 5], [4.4, 4.4]], sides: 16))
                for k in 0..<9 {
                    let a = Float(k) / 9 * 2 * .pi
                    out.rock.append(.box(c + [cos(a) * 4.1, height + 3, sin(a) * 4.1], size: [0.9, 1.0, 0.9]))
                }
                out.roof.append(.loft([c + [0, height + 2.5, 0], c + [0, height + 6.5, 0]], radii: [[3.6, 3.6], [0.1, 0.1]],
                                      sides: 16))
            }
        }
        // The gatehouse in the front wall, its arch dark, a flagpole over it.
        out.rock.append(.box([0, height / 2 + 0.5, -half], size: [8, height + 3, 5]))
        battlements(&out, center: [0, height + 4.45, -half], size: [8, 5], y: 0)
        out.iron.append(.box([0, 2.2, -half - 2.52], size: [3.2, 4.4, 0.1]))
        out.iron.append(.tube([0, height + 4, -half], [0, height + 12, -half], radius: 0.08, sides: 6))
        out.roof.append(.box([1.1, height + 11, -half], size: [2.2, 1.3, 0.05]))
        // The keep in the court.
        out.rock.append(.box([4, 4, 4], size: [12, 12, 10]))
        out.roof.append(.tiledRoof([4, 10, 4], width: 12, length: 10, rise: 3.5))
        return out
    }

    static func makeRefuge() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([0, 1.1, 0], size: [10, 4.2, 7]))
        out.roof.append(roofAlongX([0, 3.2, 0], width: 7, length: 10, rise: 3.4))
        for end: Float in [-1, 1] {
            var gable = WorldMesh()
            let n = SIMD3<Float>(end, 0, 0)
            let ids = [SIMD3<Float>(end * 5, 3.2, -3.5), [end * 5, 3.2, 3.5], [end * 5, 6.5, 0]].map { gable.vertex($0, n) }
            if end > 0 { gable.triangle(ids[0], ids[2], ids[1]) } else { gable.triangle(ids[0], ids[1], ids[2]) }
            out.trunk.append(gable)
        }
        let front = Facade(origin: [0, 0, -3.5], normal: [0, 0, -1], right: [-1, 0, 0])
        Scenery.door(&out, front, along: 1.5)
        for along: Float in [-2.5, 3.8] {
            Scenery.window(&out, front, along: along, y: 1.6, size: [0.8, 0.9], shutters: true)
        }
        out.rock.append(.box([-3, 5.6, 1.4], size: [0.8, 3, 0.8]))
        // A bench by the door.
        out.trunk.append(.box([-1, 0.45, -4.1], size: [2.4, 0.1, 0.45]))
        return out
    }

    static func makeMarketHall() -> SceneryMeshes {
        var out = SceneryMeshes()
        let length: Float = 18, width: Float = 9
        out.rock.append(.box([0, -0.5, 0], size: [length + 0.6, 1.4, width + 0.6]))
        // Stone pillars round the edge, open between, under a heavy roof.
        for i in 0...6 {
            for z: Float in [-width / 2 + 0.4, width / 2 - 0.4] {
                out.rock.append(.box([Float(i) * 3 - 9 + (i == 0 ? 0.4 : i == 6 ? -0.4 : 0), 1.9, z], size: [0.6, 3.8, 0.6]))
            }
        }
        for x: Float in [-length / 2 + 0.4, length / 2 - 0.4] {
            out.rock.append(.box([x, 1.9, 0], size: [0.6, 3.8, 0.6]))
        }
        for z: Float in [-width / 2 + 0.4, width / 2 - 0.4] { out.wall.append(.box([0, 4.0, z], size: [length, 0.5, 0.5])) }
        for x: Float in [-length / 2 + 0.4, length / 2 - 0.4] { out.wall.append(.box([x, 4.0, 0], size: [0.5, 0.5, width])) }
        out.roof.append(roofAlongX([0, 4.3, 0], width: width, length: length, rise: 3.8))
        // Stalls under it: tables with red awnings.
        for x: Float in [-6, -1.5, 3, 7] {
            out.trunk.append(.box([x, 0.85, -2], size: [2.2, 0.12, 1.0]))
            out.roof.append(.box([x, 2.4, -2.3], size: [2.4, 0.06, 1.4]))
        }
        return out
    }

    /// An arch over the road: posts in the verges either side of a `span` half-width, a banner across.
    static func banner(span: Float, sprint: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        let post = span + 1.3
        for side: Float in [-1, 1] {
            out.iron.append(.tube([0, -0.3, side * post], [0, 6.4, side * post], radius: 0.16, sides: 8))
            out.rock.append(.box([0, -0.1, side * post], size: [0.7, 0.5, 0.7]))
        }
        out.iron.append(.box([0, 6.2, 0], size: [0.2, 0.2, post * 2 + 0.3]))
        let board = SIMD3<Float>(0.06, 1.2, post * 2 - 0.6), at = SIMD3<Float>(0, 5.4, 0)
        if sprint {
            // Green, banded white top and bottom.
            out.sprintPaint.append(.box(at, size: board))
            for dy: Float in [-0.5, 0.5] { out.paint.append(.box(at + [0, dy, 0], size: [0.08, 0.12, board.z])) }
        } else {
            // White with red dots, both faces.
            out.paint.append(.box(at, size: board))
            let count = Int(board.z / 0.7)
            for k in 0..<count {
                let z = (Float(k) + 0.5) / Float(count) * board.z - board.z / 2
                for dy: Float in [-0.25, 0.25] {
                    let shift: Float = (k % 2 == 0) == (dy > 0) ? 0 : 0.35
                    guard abs(z + shift) < board.z / 2 - 0.2 else { continue }
                    out.climbPaint.append(.ellipsoid(at + [0, dy, z + shift], radii: [0.05, 0.18, 0.18], rings: 4, segments: 10))
                }
            }
        }
        return out
    }

    static func makeBoat() -> SceneryMeshes {
        var out = SceneryMeshes()
        // A red hull, half under the water, a white wheelhouse, a mast and boom.
        out.roof.append(.ellipsoid([0, -0.1, 0], radii: [4.4, 1.2, 1.6], rings: 8, segments: 16))
        out.wall.append(.box([0.2, 0.95, 0], size: [7.4, 0.18, 2.6]))
        out.wall.append(.box([1.0, 1.95, 0], size: [1.9, 1.9, 1.7]))
        out.roof.append(.box([1.0, 2.95, 0], size: [2.1, 0.12, 1.9]))
        for z: Float in [-0.86, 0.86] { out.glass.append(.box([1.0, 2.3, z], size: [1.4, 0.55, 0.04])) }
        out.glass.append(.box([1.96, 2.3, 0], size: [0.04, 0.55, 1.3]))
        out.iron.append(.tube([-1.2, 1.0, 0], [-1.2, 7.0, 0], radius: 0.07, sides: 6))
        out.iron.append(.tube([-1.2, 2.4, 0], [-3.9, 1.8, 0], radius: 0.05, sides: 6))
        return out
    }
}
