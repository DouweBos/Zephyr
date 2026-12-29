import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Spectators stand on what the near tiles draw under their feet: pavement, kerb, verge or grass, not inside it.
struct SpectatorFootingTests {
    /// The top of the tile's ground and road ribbons straight down through (`x`, `y`).
    struct Surfaces {
        var triangles: [[SIMD3<Float>]] = []
        var cells: [SIMD2<Int>: [Int]] = [:]

        mutating func add(_ mesh: WorldMesh) {
            for t in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.positions[Int(mesh.indices[t])], b = mesh.positions[Int(mesh.indices[t + 1])]
                let c = mesh.positions[Int(mesh.indices[t + 2])]
                let lo = simd_min(simd_min(a, b), c), hi = simd_max(simd_max(a, b), c)
                for i in Int(floor(lo.x / 2))...Int(floor(hi.x / 2)) {
                    for j in Int(floor(lo.z / 2))...Int(floor(hi.z / 2)) { cells[SIMD2(i, j), default: []].append(triangles.count) }
                }
                triangles.append([a, b, c])
            }
        }

        func top(_ x: Float, _ z: Float) -> Float? {
            var best: Float?
            for k in cells[SIMD2(Int(floor(x / 2)), Int(floor(z / 2)))] ?? [] {
                let a = triangles[k][0], b = triangles[k][1], c = triangles[k][2]
                let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                guard abs(d) > 1e-9 else { continue }
                let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
                let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
                guard u >= -1e-4, v >= -1e-4, u + v <= 1 + 1e-4 else { continue }
                let y = u * a.y + v * b.y + (1 - u - v) * c.y
                best = max(best ?? -.infinity, y)
            }
            return best
        }
    }

    @Test func spectatorsStandOnThePavementVergeOrGrass() {
        let map = WorldMap.aeolia
        let people = WorldLife.aeolia.filter { $0.kind == .fan }
        let tiles = Set(people.map { TileKey(level: 0, x: Int(floor($0.x / 256)), y: Int(floor($0.y / 256))) })
            .sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        // Every fifth tile with people in it: towns, line crowds, the Alpe's hairpins and the Koppenberg.
        var worst = 0.0, checked = 0, onRoad = 0
        for key in stride(from: 0, to: tiles.count, by: 5).map({ tiles[$0] }) {
            var surfaces = Surfaces()
            surfaces.add(TerrainTiles.terrain(key, map: map))
            for dx in -1...1 {
                for dy in -1...1 { surfaces.add(TerrainTiles.roads(TileKey(level: 0, x: key.x + dx, y: key.y + dy), map: map)) }
            }
            let drawn = DrawnGround(map: map, minX: key.minX, minY: key.minY, size: key.size)
            var scenery = SceneryMeshes()
            Scenery.life(key, map: map, ground: drawn, into: &scenery)
            for fan in scenery.instances where fan.kind == .fan {
                let p = fan.transform.columns.3
                guard let top = surfaces.top(p.x, p.z) else { continue }
                let ground = drawn.sample(Double(p.x), -Double(p.z))
                if Double(top) > ground.height + 0.03 { onRoad += 1 }
                worst = max(worst, abs(Double(p.y - top)))
                checked += 1
            }
        }
        #expect(checked > 500 && onRoad > 100, "\(checked) people checked, \(onRoad) on a pavement or verge")
        #expect(worst < 0.03, "feet \(worst) m off the surface under them")
    }
}
