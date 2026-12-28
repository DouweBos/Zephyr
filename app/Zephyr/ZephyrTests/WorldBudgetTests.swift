import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's cost where it's busiest, as an Instruments-free proxy for 60 fps on an A17-class iPhone:
/// draw calls (a mesh part each) and triangles in what the chase camera's frustum keeps of everything streamed round the
/// rider, as RealityKit culls it: per entity, by its bounds.
@MainActor
@Suite(.serialized)
struct WorldBudgetTests {
    struct Cost: CustomStringConvertible {
        var drawCalls = 0, triangles = 0, entities = 0
        /// Triangles by mesh name (a tile part, grass, the sky, a rider's parts), for the report.
        var byName: [String: Int] = [:]
        var description: String { "\(drawCalls) draw calls, \(triangles / 1000)k triangles, \(entities) entities" }
    }

    /// `camera` culls by a 16:9 frustum (a phone held landscape) as the scene's camera sees.
    static func cost(of root: Entity, camera: PerspectiveCamera? = nil) -> Cost {
        var cost = Cost()
        let frustum = camera.map(Frustum.init)
        func visit(_ entity: Entity) {
            guard entity.isEnabled else { return }
            cost.entities += 1
            if let model = entity.components[ModelComponent.self],
               frustum?.sees(entity.visualBounds(recursive: false, relativeTo: nil)) ?? true {
                for mesh in model.mesh.contents.models {
                    for part in mesh.parts {
                        let triangles = (part.triangleIndices?.count ?? 0) / 3
                        cost.drawCalls += 1
                        cost.triangles += triangles
                        cost.byName[mesh.id, default: 0] += triangles
                    }
                }
            }
            entity.children.forEach(visit)
        }
        visit(root)
        return cost
    }

    /// A camera's view volume as six inward planes.
    struct Frustum {
        var planes: [SIMD4<Float>] = []

        init(_ camera: PerspectiveCamera) {
            let m = camera.transformMatrix(relativeTo: nil)
            let eye = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            let right = simd_normalize(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z))
            let up = simd_normalize(SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z))
            let ahead = -simd_normalize(SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
            let v = camera.camera.fieldOfViewInDegrees * .pi / 360, h = atan(tan(v) * 16 / 9)
            func plane(_ n: SIMD3<Float>) -> SIMD4<Float> { SIMD4(n, -simd_dot(n, eye)) }
            planes = [plane(ahead), plane(simd_normalize(ahead * sin(v) + up * cos(v))),
                      plane(simd_normalize(ahead * sin(v) - up * cos(v))), plane(simd_normalize(ahead * sin(h) + right * cos(h))),
                      plane(simd_normalize(ahead * sin(h) - right * cos(h)))]
        }

        func sees(_ box: BoundingBox) -> Bool {
            guard !box.isEmpty else { return false }
            let corners = (0..<8).map { k in
                SIMD3(k & 1 == 0 ? box.min.x : box.max.x, k & 2 == 0 ? box.min.y : box.max.y, k & 4 == 0 ? box.min.z : box.max.z)
            }
            return planes.allSatisfy { p in corners.contains { simd_dot(SIMD3(p.x, p.y, p.z), $0) + p.w >= 0 } }
        }
    }

    /// A phone's budget for what the camera draws at 60 fps on an A17-class iPhone.
    static let drawCallBudget = 600
    static let triangleBudget = 1_500_000
    /// The riders' share of it: the pack near the camera in Zephyr World's bodies, the rest distant.
    static let riderTriangleBudget = 150_000
    nonisolated static let views = ["polder", "hills", "village", "alpine-climb", "ventoux-forest", "alpe-hairpins", "fort-street"]

    @Test func distantRidersAreAQuarterTheTrianglesInADozenDrawCalls() {
        let rider = RiderAvatar()
        #expect(rider.dressed != nil)
        let near = Self.cost(of: rider.root)
        rider.detail(near: false)
        let far = Self.cost(of: rider.root)
        #expect(far.triangles * 4 < near.triangles && near.triangles < 40_000)
        #expect(far.drawCalls <= 12 && near.drawCalls > 30)
        rider.detail(near: true)
        #expect(Self.cost(of: rider.root).triangles == near.triangles)
    }

    @Test(arguments: views)
    func theBusiestViewsStayInBudget(name: String) throws {
        let view = try #require(WorldRenderSnapshotTests.views.first { $0.name == name })
        let route = try #require(RouteLibrary.route(id: view.route))
        let scene = WorldScene()
        let here = route.position(at: view.distance)
        scene.loadImmediately(around: here.x, here.y)
        scene.cameraMode = view.camera
        scene.update(route: route, distance: view.distance, cadence: 85, speed: 8, dt: 1)
        let all = Self.cost(of: scene.root)
        let cost = Self.cost(of: scene.root, camera: scene.camera)
        let rider = Self.cost(of: scene.avatar.root)
        let riders = scene.riders.reduce(0) { $0 + Self.cost(of: $1.root, camera: scene.camera).triangles }
        let scenery = cost.triangles - riders
        let riderParts = rider.byName.sorted { $0.value > $1.value }.map { "    \($0.key): \($0.value / 1000)k" }
        let parts = cost.byName.sorted { $0.value > $1.value }.map { "  \($0.key): \($0.value / 1000)k" }
        let lines = ["\(name): \(cost) in view; \(all) streamed",
                     "  scenery \(scenery / 1000)k, riders \(riders / 1000)k triangles in view",
                     "  \(scene.riders.count) riders, your own \(rider)"] + riderParts
            + ["  in view, by mesh:"] + parts
        try FileManager.default.createDirectory(at: SnapshotWriter.folder, withIntermediateDirectories: true)
        let file = SnapshotWriter.folder.appendingPathComponent("budget-\(name).txt")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        #expect(cost.drawCalls <= Self.drawCallBudget)
        #expect(riders <= Self.riderTriangleBudget)
        #expect(cost.triangles <= Self.triangleBudget)
    }
}
