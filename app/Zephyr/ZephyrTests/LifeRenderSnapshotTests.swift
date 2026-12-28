import Foundation
import RealityKit
import simd
import Testing
@testable import Zephyr

/// The built-in world's still life up close, rendered by RealityKit to `build/snapshots/world/asset-life.png`: the
/// farm animals standing and lying, the boats and the spectators.
@MainActor
@Suite(.serialized)
struct LifeRenderSnapshotTests {
    @Test func farmAnimalsLoad() {
        for name in ["cow", "cow_lying", "sheep", "sheep_lying", "horse", "horse_lying"] {
            #expect((FarmAnimals.models[name]?.count ?? 0) > 300, "\(name)")
        }
        // Standing about the height make_animals.py scales them to, facing -z with the head out front.
        let cow = FarmAnimals.meshes("cow", buckets: [\.paint, \.iron, \.paint])
        let ys = (cow.paint.positions + cow.iron.positions).map(\.y)
        #expect((1.0...1.6).contains(ys.max() ?? 0))
    }

    @Test func farmAnimalsAreSmoothShaded() {
        // Corners are shared across smooth faces, so far fewer vertices than three per triangle, and neighbouring
        // faces mostly agree on their corners' normals.
        let cow = FarmAnimals.meshes("cow", buckets: [\.paint, \.iron, \.paint])
        for mesh in [cow.paint, cow.iron] {
            #expect(mesh.positions.count * 2 < mesh.triangleCount * 3)
            var split = 0
            for t in stride(from: 0, to: mesh.indices.count, by: 3) {
                let ns = (0..<3).map { mesh.normals[Int(mesh.indices[t + $0])] }
                if simd_dot(ns[0], ns[1]) > 0.99999 && simd_dot(ns[1], ns[2]) > 0.99999 { split += 1 }
            }
            #expect(split * 4 < mesh.triangleCount, "flat triangles \(split) of \(mesh.triangleCount)")
        }
    }

    @Test func lifeLineup() async throws {
        let scene = WorldScene()
        let models: [SceneryMeshes] = Scenery.cows + Scenery.sheep + Scenery.horses + Array(Scenery.fans.prefix(4))
        var lineup = SceneryMeshes()
        for (k, model) in models.enumerated() {
            var m = matrix_identity_float4x4
            m.columns.0 = [0, 0, -1, 0]
            m.columns.2 = [1, 0, 0, 0]
            m.columns.3 = SIMD4(Float(k) * 3.4, 0, 0, 1)
            lineup.append(model, transform: m)
        }
        let geometry = TileGeometry(key: TileKey(level: 0, x: 999, y: 999), terrain: WorldRenderSnapshotTests.lawn(),
                                    road: WorldMesh(), scenery: lineup)
        let stage = Entity()
        stage.position = [0, 400, 0]
        scene.root.addChild(stage)
        scene.install(geometry)
        scene.root.children[scene.root.children.count - 1].setParent(stage, preservingWorldTransform: false)
        scene.avatar.root.position = [-12, 400, 6]
        let middle = Float(models.count - 1) * 1.7
        scene.camera.look(at: [middle, 400.9, 0], from: [middle - 4, 403.5, 19], relativeTo: nil)
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(scene, width: 2000, height: 700), name: "asset-life")
    }
}
