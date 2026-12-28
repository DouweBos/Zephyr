import Foundation
import RealityKit
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's cost where it's busiest, as an Instruments-free proxy for 60 fps on an A17-class iPhone:
/// draw calls (a mesh part each) and triangles in everything streamed round the rider.
@MainActor
@Suite(.serialized)
struct WorldBudgetTests {
    struct Cost: CustomStringConvertible {
        var drawCalls = 0, triangles = 0, entities = 0
        /// Triangles by mesh name (a tile part, grass, the sky, a rider's parts), for the report.
        var byName: [String: Int] = [:]
        var description: String { "\(drawCalls) draw calls, \(triangles / 1000)k triangles, \(entities) entities" }
    }

    static func cost(of root: Entity) -> Cost {
        var cost = Cost()
        func visit(_ entity: Entity) {
            guard entity.isEnabled else { return }
            cost.entities += 1
            if let model = entity.components[ModelComponent.self] {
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

    /// The view, and its budget: measured December 2026 with a tenth's headroom, so a change that adds much shows up
    /// here. Frustum culling draws about a third of it from the chase camera.
    struct Budget: Sendable {
        let view: String, drawCalls: Int, triangles: Int
    }

    nonisolated static let budgets = [
        Budget(view: "polder", drawCalls: 1050, triangles: 2_700_000),
        Budget(view: "hills", drawCalls: 1270, triangles: 22_000_000),
        Budget(view: "village", drawCalls: 1250, triangles: 3_800_000),
        Budget(view: "alpine-climb", drawCalls: 1480, triangles: 5_300_000),
        Budget(view: "ventoux-forest", drawCalls: 1330, triangles: 8_400_000)
    ]

    @Test func distantRidersAreATenthTheTrianglesInADozenDrawCalls() {
        let rider = RiderAvatar()
        let near = Self.cost(of: rider.root)
        rider.detail(near: false)
        let far = Self.cost(of: rider.root)
        #expect(far.triangles * 8 < near.triangles)
        #expect(far.drawCalls <= 12 && near.drawCalls > 30)
        rider.detail(near: true)
        #expect(Self.cost(of: rider.root).triangles == near.triangles)
    }

    @Test(arguments: budgets.map(\.view))
    func theBusiestViewsStayInBudget(name: String) throws {
        let view = try #require(WorldRenderSnapshotTests.views.first { $0.name == name })
        let budget = try #require(Self.budgets.first { $0.view == name })
        let route = try #require(RouteLibrary.route(id: view.route))
        let scene = WorldScene()
        let here = route.position(at: view.distance)
        scene.loadImmediately(around: here.x, here.y)
        scene.update(route: route, distance: view.distance, cadence: 85, speed: 8, dt: 1)
        let cost = Self.cost(of: scene.root)
        let rider = Self.cost(of: scene.avatar.root)
        let riderParts = rider.byName.sorted { $0.value > $1.value }.map { "    \($0.key): \($0.value / 1000)k" }
        let parts = cost.byName.sorted { $0.value > $1.value }.map { "  \($0.key): \($0.value / 1000)k" }
        let lines = ["\(name): \(cost)", "  \(scene.riders.count) riders, your own \(rider)"] + riderParts + parts
        try FileManager.default.createDirectory(at: SnapshotWriter.folder, withIntermediateDirectories: true)
        let file = SnapshotWriter.folder.appendingPathComponent("budget-\(name).txt")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        #expect(cost.drawCalls <= budget.drawCalls)
        #expect(cost.triangles <= budget.triangles)
    }
}
