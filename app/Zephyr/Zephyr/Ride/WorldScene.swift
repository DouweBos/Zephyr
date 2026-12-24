// Ride/WorldScene.swift
// Zephyr
//
// The RealityKit side of Zephyr Ride: turns the route's chunk geometry into entities near the rider, keeps the sky,
// sun and chase camera with them, and moves the avatar along the road.

import Foundation
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class WorldScene {
    enum CameraMode: CaseIterable { case chase, high, side }

    let root = Entity()
    let frame: WorldFrame
    let avatar: RiderAvatar
    var cameraMode: CameraMode = .chase

    private let camera = PerspectiveCamera()
    private let sky: ModelEntity
    private let sun = DirectionalLight()
    private var materials: [WorldSurface: SimpleMaterial] = [:]
    private var geometry: [Int: ChunkGeometry] = [:]
    private var chunks: [Int: Entity] = [:]
    private var building: Set<Int> = []
    private var cameraPosition: SIMD3<Float>?
    private var crank: Float = 0

    /// Chunks (1 km each) kept loaded behind and ahead of the rider.
    static let behind = 1, ahead = 4

    init(route: Route) {
        frame = WorldFrame(route: route)
        avatar = RiderAvatar()
        for surface in WorldSurface.allCases {
            materials[surface] = SimpleMaterial(color: .init(Theme.World.color(surface)), roughness: 0.9, isMetallic: false)
        }
        var skyMaterial = UnlitMaterial(color: .init(Theme.World.sky))
        skyMaterial.faceCulling = .front
        sky = ModelEntity(mesh: .generateSphere(radius: 4500), materials: [skyMaterial])
        camera.camera.fieldOfViewInDegrees = 62
        camera.camera.near = 0.2
        camera.camera.far = 9000
        sun.light.intensity = 9000
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 40, depthBias: 2)
        sun.look(at: [0, 0, 0], from: [-300, 500, 200], relativeTo: nil)
        root.addChild(sky)
        root.addChild(sun)
        root.addChild(camera)
        root.addChild(avatar.root)
    }

    /// Moves everything to the rider's place on the road; `dt` smooths the camera.
    func update(distance: Double, cadence: Double, dt: Float) {
        loadChunks(around: distance)
        let center = frame.center(at: distance)
        let forward = frame.forward(at: distance)
        let right = frame.right(at: distance)
        let ahead = frame.center(at: distance + 3)
        // Ride on the right-hand lane, pitched with the road.
        let position = center + right * 1.6
        avatar.root.look(at: ahead + right * 1.6, from: position, relativeTo: nil)
        crank += Float(cadence / 60 * 2 * .pi) * dt
        avatar.pedal(crank: crank)

        let up = SIMD3<Float>(0, 1, 0)
        let goal: SIMD3<Float>, target: SIMD3<Float>
        switch cameraMode {
        case .chase: goal = position - forward * 5.5 + up * 2.1; target = position + forward * 6 + up * 0.9
        case .high: goal = position - forward * 14 + up * 9; target = position + forward * 10
        case .side: goal = position + right * 4.5 + up * 1.4 + forward * 0.5; target = position + up * 0.9
        }
        let smoothing = 1 - exp(-dt * 5)
        let current = cameraPosition.map { $0 + (goal - $0) * smoothing } ?? goal
        // Never under the ground beside a climb.
        cameraPosition = SIMD3(current.x, max(current.y, center.y + 0.8), current.z)
        camera.look(at: target, from: cameraPosition ?? goal, relativeTo: nil)
        sky.position = cameraPosition ?? goal
        sun.position = position
    }

    private func loadChunks(around distance: Double) {
        let count = WorldGeometry.chunkCount(frame.route)
        let here = Int(frame.route.wrap(distance) / Route.spacing) / WorldGeometry.pointsPerChunk
        let wanted = Set((-Self.behind...Self.ahead).map { (here + $0 + count) % count })
        for index in chunks.keys where !wanted.contains(index) {
            chunks[index]?.removeFromParent()
            chunks[index] = nil
        }
        for index in wanted where chunks[index] == nil {
            if let geometry = geometry[index] {
                let entity = makeEntity(geometry)
                root.addChild(entity)
                chunks[index] = entity
            } else if !building.contains(index) {
                building.insert(index)
                let frame = frame
                Task.detached(priority: .userInitiated) {
                    let built = WorldGeometry.chunk(index, frame: frame)
                    await MainActor.run { [weak self] in
                        self?.geometry[index] = built
                        self?.building.remove(index)
                    }
                }
            }
        }
    }

    private func makeEntity(_ geometry: ChunkGeometry) -> Entity {
        let entity = Entity()
        for (surface, mesh) in geometry.meshes where !mesh.isEmpty {
            var descriptor = MeshDescriptor(name: "chunk-\(geometry.index)-\(surface)")
            descriptor.positions = MeshBuffers.Positions(mesh.positions)
            descriptor.normals = MeshBuffers.Normals(mesh.normals)
            descriptor.primitives = .triangles((0..<UInt32(mesh.positions.count)).map { $0 })
            guard let resource = try? MeshResource.generate(from: [descriptor]), let material = materials[surface] else { continue }
            entity.addChild(ModelEntity(mesh: resource, materials: [material]))
        }
        return entity
    }

    func cycleCamera() {
        let all = CameraMode.allCases
        cameraMode = all[(all.firstIndex(of: cameraMode)! + 1) % all.count]
    }
}

/// A low-poly rider on a bike, legs turning with the cranks. Local axes: -z forward, +y up.
@MainActor
final class RiderAvatar {
    let root = Entity()
    private var thighs: [ModelEntity] = []
    private var shins: [ModelEntity] = []
    private let bottomBracket = SIMD3<Float>(0, 0.3, 0)
    private let hip = SIMD3<Float>(0, 0.98, 0.2)
    private let segment: Float = 0.47

    init() {
        let frameMaterial = SimpleMaterial(color: .init(Theme.World.color(.road)), roughness: 0.4, isMetallic: true)
        let jersey = SimpleMaterial(color: .init(Theme.World.jersey), roughness: 0.7, isMetallic: false)
        let skin = SimpleMaterial(color: .init(Theme.World.skin), roughness: 0.8, isMetallic: false)
        let tyre = SimpleMaterial(color: .init(Theme.World.color(.road)), roughness: 0.9, isMetallic: false)

        for z: Float in [0.52, -0.52] {
            let wheel = ModelEntity(mesh: .generateCylinder(height: 0.03, radius: 0.34), materials: [tyre])
            wheel.position = [0, 0.34, z]
            wheel.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
            root.addChild(wheel)
        }
        func bar(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ material: SimpleMaterial, width: Float = 0.04) {
            let entity = ModelEntity(mesh: .generateBox(size: [width, width, simd_length(to - from)]), materials: [material])
            entity.look(at: to, from: (from + to) / 2, relativeTo: root)
            root.addChild(entity)
        }
        bar([0, 0.34, 0.52], bottomBracket, frameMaterial)
        bar(bottomBracket, [0, 0.9, 0.15], frameMaterial)
        bar(bottomBracket, [0, 0.85, -0.42], frameMaterial)
        bar([0, 0.9, 0.15], [0, 0.85, -0.42], frameMaterial)
        bar([0, 0.85, -0.42], [0, 0.34, -0.52], frameMaterial)
        bar([0, 0.9, 0.15], [0, 0.34, 0.52], frameMaterial)
        bar([-0.2, 0.95, -0.5], [0.2, 0.95, -0.5], frameMaterial, width: 0.03)

        bar(hip, [0, 1.33, -0.32], jersey, width: 0.3)
        let head = ModelEntity(mesh: .generateSphere(radius: 0.12), materials: [skin])
        head.position = [0, 1.47, -0.45]
        root.addChild(head)
        let helmet = ModelEntity(mesh: .generateSphere(radius: 0.135), materials: [jersey])
        helmet.position = [0, 1.52, -0.43]
        helmet.scale = [1, 0.7, 1.25]
        root.addChild(helmet)
        for x: Float in [-0.17, 0.17] { bar([x, 1.3, -0.3], [x * 1.1, 0.96, -0.5], skin, width: 0.07) }
        for _ in 0..<2 {
            let thigh = ModelEntity(mesh: .generateBox(size: [0.12, 0.12, segment]), materials: [jersey])
            let shin = ModelEntity(mesh: .generateBox(size: [0.09, 0.09, segment]), materials: [skin])
            root.addChild(thigh)
            root.addChild(shin)
            thighs.append(thigh)
            shins.append(shin)
        }
        pedal(crank: 0)
    }

    /// Two-bone leg: the knee sits where thigh and shin of fixed length meet, bent forward.
    func pedal(crank: Float) {
        for leg in 0..<2 {
            let angle = crank + Float(leg) * .pi
            let x: Float = leg == 0 ? -0.11 : 0.11
            let hipPoint = hip + SIMD3(x, 0, 0)
            let foot = bottomBracket + SIMD3(x, -sin(angle) * 0.17, -cos(angle) * 0.17)
            let reach = foot - hipPoint
            let distance = min(simd_length(reach), segment * 2 - 0.01)
            let along = simd_normalize(reach)
            var bend = SIMD3<Float>(0, -along.z, along.y)
            if bend.z > 0 { bend = -bend }
            let knee = hipPoint + along * (distance / 2) + bend * sqrt(max(0, segment * segment - distance * distance / 4))
            thighs[leg].look(at: knee, from: (hipPoint + knee) / 2, relativeTo: root)
            shins[leg].look(at: foot, from: (knee + foot) / 2, relativeTo: root)
        }
    }
}
