// Ride/World/RiderAvatar.swift
// Zephyr
//
// The rider and their bike, modelled from smooth shapes: a road frame with spoked wheels and drop bars, and a rider in
// jersey, bibs, socks and helmet whose legs turn the cranks. Local axes: -z forward, +y up, x to the right.

import Foundation
import RealityKit
import simd
import SwiftUI

@MainActor
final class RiderAvatar {
    let root = Entity()
    private var thighs: [Entity] = []
    private var shins: [Entity] = []
    private var shoes: [Entity] = []
    private var wheels: [Entity] = []
    private let crankArm = Entity()
    private var wheelAngle: Float = 0

    // The bike's geometry, metres.
    nonisolated static let wheelRadius: Float = 0.34
    nonisolated static let rearAxle = SIMD3<Float>(0, 0.34, 0.5)
    nonisolated static let frontAxle = SIMD3<Float>(0, 0.34, -0.5)
    nonisolated static let bottomBracket = SIMD3<Float>(0, 0.27, 0.09)
    nonisolated static let seatCluster = SIMD3<Float>(0, 0.82, 0.25)
    nonisolated static let headTop = SIMD3<Float>(0, 0.87, -0.37)
    nonisolated static let headBottom = SIMD3<Float>(0, 0.71, -0.41)
    nonisolated static let crankLength: Float = 0.17
    nonisolated static let thighLength: Float = 0.45
    nonisolated static let shinLength: Float = 0.44
    nonisolated static let hip = SIMD3<Float>(0, 1.0, 0.27)

    /// What a rider wears and rides.
    struct Kit {
        var jersey = Theme.World.jersey
        /// Side panels, the back band, collar, grippers and sock stripes.
        var accent = Theme.World.helmet
        var skin = Theme.World.skin
        var hair = Theme.World.trunk
        var frame = Theme.World.frame
    }

    init(kit: Kit = Kit()) {
        let frame = Self.pbr(kit.frame, roughness: 0.35, clearcoat: 1)
        let dark = Self.pbr(Theme.World.tyre, roughness: 0.85)
        let metal = Self.pbr(Theme.World.tyre, roughness: 0.3, metallic: 1)
        let lens = Self.pbr(Theme.World.tyre, roughness: 0.12, metallic: 1)
        let materials = Self.materials(kit)

        // Everything that doesn't move on its own is one entity: RealityKit's per-frame cost grows with entities.
        let bottle = Self.pbr(kit.accent, roughness: 0.35)
        root.addChild(Self.model([(Self.frameMesh(), frame), (Self.cockpitMesh(), dark), (Self.glassesMesh(), lens),
                                  (Self.drivetrain(), metal), (Self.bottle(), bottle)]
                                 + Self.covered(RiderBody.meshes, materials)))
        let front = Self.model([(Self.tyreMesh(), dark), (Self.rimAndSpokes(), metal), (Self.rotor(), metal)])
        let rear = Self.model([(Self.tyreMesh(), dark), (Self.rimAndSpokes(), metal), (Self.rotor(), metal), (Self.cassette(), metal)])
        for (axle, wheel) in [(Self.rearAxle, rear), (Self.frontAxle, front)] {
            wheel.position = axle
            root.addChild(wheel)
            wheels.append(wheel)
        }
        crankArm.position = Self.bottomBracket
        crankArm.addChild(Self.model([(Self.crankMesh(), metal)]))
        root.addChild(crankArm)

        let thighModel = Self.model(Self.covered(RiderLimbs.thigh, materials))
        let shinModel = Self.model(Self.covered(RiderLimbs.shin, materials))
        let shoeModel = Self.model(Self.covered(RiderLimbs.shoe, materials))
        for _ in 0..<2 {
            let thigh = thighModel.clone(recursive: false), shin = shinModel.clone(recursive: false)
            let shoe = shoeModel.clone(recursive: false)
            [thigh, shin, shoe].forEach { root.addChild($0) }
            thighs.append(thigh)
            shins.append(shin)
            shoes.append(shoe)
        }
        pedal(crank: 0, speed: 0, dt: 0)
    }

    /// Fabric has sheen, the helmet and shoes a lacquered shell.
    static func materials(_ kit: Kit) -> [RiderCover: any RealityKit.Material] {
        let strap = pbr(Theme.World.bibs, roughness: 0.6), rubber = pbr(Theme.World.tyre, roughness: 0.7)
        return [
            .jersey: pbr(kit.jersey, roughness: 0.68, sheen: true),
            .accent: pbr(kit.accent, roughness: 0.62, sheen: true),
            .gripper: pbr(kit.accent, roughness: 0.45),
            .bibs: pbr(Theme.World.bibs, roughness: 0.48, sheen: true),
            .skin: pbr(kit.skin, roughness: 0.55),
            .hair: pbr(kit.hair, roughness: 0.75, sheen: true),
            .glove: strap, .strap: strap,
            .sock: pbr(Theme.World.helmet, roughness: 0.85, sheen: true),
            .shoe: pbr(Theme.World.helmet, roughness: 0.3, clearcoat: 0.8),
            .sole: rubber, .vent: rubber,
            .helmet: pbr(Theme.World.helmet, roughness: 0.25, clearcoat: 1)
        ]
    }

    static func covered(_ meshes: [RiderCover: WorldMesh], _ materials: [RiderCover: any RealityKit.Material])
        -> [(WorldMesh, any RealityKit.Material)] {
        RiderCover.allCases.compactMap { cover in meshes[cover].flatMap { mesh in materials[cover].map { (mesh, $0) } } }
    }

    /// One entity, one mesh part per material.
    static func model(_ parts: [(WorldMesh, any RealityKit.Material)]) -> ModelEntity {
        let parts = parts.filter { !$0.0.isEmpty }
        let descriptors = parts.enumerated().map { i, part in part.0.descriptor(named: "part", material: UInt32(i)) }
        let mesh = (try? MeshResource.generate(from: descriptors)) ?? .generateBox(size: 0.01)
        return ModelEntity(mesh: mesh, materials: parts.map(\.1))
    }

    /// `sheen` gives fabric its soft rim of light.
    static func pbr(_ color: Color, roughness: Float, metallic: Float = 0, clearcoat: Float = 0,
                    sheen: Bool = false) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if sheen { material.sheen = .init(tint: .init(color.mix(with: Theme.World.helmet, by: 0.5))) }
        material.baseColor = .init(tint: .init(color))
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        material.clearcoat = .init(floatLiteral: clearcoat)
        return material
    }

    /// Turns the cranks and the wheels; the legs follow the pedals with a two-bone knee bent forward.
    func pedal(crank: Float, speed: Float, dt: Float) {
        wheelAngle -= speed / Self.wheelRadius * dt
        for wheel in wheels { wheel.orientation = simd_quatf(angle: wheelAngle, axis: [1, 0, 0]) }
        crankArm.orientation = simd_quatf(angle: -crank, axis: [1, 0, 0])
        for leg in 0..<2 {
            let angle = crank + Float(leg) * .pi
            let x: Float = leg == 0 ? 0.1 : -0.1
            let hip = Self.hip + SIMD3(x, 0, 0)
            // Viewed from the right the cranks turn clockwise: the lower pedal sweeps back.
            let pedalPoint = Self.bottomBracket + SIMD3(x * 1.05, -cos(angle) * Self.crankLength, sin(angle) * Self.crankLength)
            let ankle = pedalPoint + SIMD3(0, 0.07, 0.04)
            let reach = ankle - hip
            let distance = min(simd_length(reach), Self.thighLength + Self.shinLength - 0.005)
            let along = simd_normalize(reach)
            // Knees bend forward: perpendicular to the leg, in the bike's plane, towards -z.
            var bend = simd_normalize(SIMD3(0, -along.z, along.y))
            if bend.z > 0 { bend = -bend }
            let a = Self.thighLength, b = Self.shinLength
            let alongKnee = (a * a - b * b + distance * distance) / (2 * distance)
            let knee = hip + along * alongKnee + bend * sqrt(max(0, a * a - alongKnee * alongKnee))
            thighs[leg].look(at: knee, from: hip, relativeTo: root)
            shins[leg].look(at: ankle, from: knee, relativeTo: root)
            shoes[leg].position = pedalPoint + SIMD3(0, 0.03, 0)
            shoes[leg].orientation = simd_quatf(angle: 0.25 - 0.2 * sin(angle), axis: [1, 0, 0])
        }
    }
}

// MARK: - Bike

extension RiderAvatar {
    static func frameMesh() -> WorldMesh {
        var mesh = WorldMesh()
        let bb = bottomBracket, seat = seatCluster
        mesh.append(.loft([bb, headBottom], radii: [[0.026, 0.03], [0.022, 0.024]]))
        mesh.append(.loft([seat, headTop], radii: [[0.017, 0.019], [0.02, 0.022]]))
        mesh.append(.loft([bb, seat + SIMD3(0, 0.02, 0.006)], radii: [[0.024, 0.024], [0.016, 0.016]]))
        mesh.append(.loft([headBottom + SIMD3(0, -0.02, -0.005), headTop + SIMD3(0, 0.02, 0.005)],
                          radii: [[0.026, 0.026], [0.022, 0.022]]))
        for side: Float in [-1, 1] {
            let dropout = rearAxle + SIMD3(side * 0.06, 0, 0)
            mesh.append(.loft([bb + SIMD3(side * 0.035, 0, 0), dropout], radii: [[0.012, 0.016], [0.009, 0.01]], sides: 8))
            mesh.append(.loft([seat + SIMD3(side * 0.02, -0.03, 0.01), dropout], radii: [[0.01, 0.01], [0.008, 0.008]], sides: 8))
            let fork = frontAxle + SIMD3(side * 0.05, 0, 0)
            let crown = headBottom + SIMD3(side * 0.035, -0.02, 0)
            mesh.append(.loft([crown, crown + (fork - crown) * 0.55 + SIMD3(0, 0, -0.015), fork],
                              radii: [[0.016, 0.02], [0.012, 0.015], [0.008, 0.009]], sides: 8))
        }
        // Seatpost and saddle.
        let saddle = SIMD3<Float>(0, 0.99, 0.3)
        mesh.append(.tube(seat, saddle - SIMD3(0, 0.03, 0), radius: 0.014))
        mesh.append(.loft([saddle + SIMD3(0, 0, 0.1), saddle, saddle + SIMD3(0, -0.005, -0.15)],
                          radii: [[0.07, 0.025], [0.05, 0.022], [0.018, 0.015]], up: [0, 1, 0]))
        // Stem.
        mesh.append(.tube(headTop + SIMD3(0, 0.02, 0), headTop + SIMD3(0, 0.035, -0.1), radius: 0.016))
        return mesh
    }

    /// Bars with drops and hoods, taped dark.
    static func cockpitMesh() -> WorldMesh {
        var mesh = WorldMesh()
        let clamp = headTop + SIMD3(0, 0.035, -0.1)
        mesh.append(.tube(clamp + SIMD3(-0.21, 0, 0), clamp + SIMD3(0.21, 0, 0), radius: 0.013))
        for side: Float in [-1, 1] {
            let x = side * 0.21
            let path: [SIMD3<Float>] = [
                clamp + SIMD3(x, 0, 0), clamp + SIMD3(x, -0.005, -0.06), clamp + SIMD3(x, -0.04, -0.09),
                clamp + SIMD3(x, -0.1, -0.08), clamp + SIMD3(x, -0.13, -0.04), clamp + SIMD3(x, -0.135, 0.03)
            ]
            mesh.append(.loft(path, radii: Array(repeating: [0.012, 0.012], count: path.count), sides: 8))
            // Brake hood on top of the curve.
            mesh.append(.loft([clamp + SIMD3(x, 0.005, -0.05), clamp + SIMD3(x, 0.03, -0.1)],
                              radii: [[0.018, 0.02], [0.014, 0.016]], sides: 8))
        }
        return mesh
    }

    static func tyreMesh() -> WorldMesh {
        WorldMesh.torus(major: wheelRadius - 0.012, minor: 0.013, segments: 48, sides: 8)
            .transformed(simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0])), offset: .zero)
    }

    /// Deep rims and bladed spokes, laced to a hub.
    static func rimAndSpokes() -> WorldMesh {
        var mesh = WorldMesh()
        let turn = simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0]))
        mesh.append(WorldMesh.torus(major: wheelRadius - 0.045, minor: 0.02, segments: 40, sides: 6), transform: turn)
        mesh.append(.tube([-0.05, 0, 0], [0.05, 0, 0], radius: 0.02, sides: 8))
        for k in 0..<20 {
            let a = Float(k) / 20 * 2 * .pi
            let side: Float = k % 2 == 0 ? -0.035 : 0.035
            mesh.append(.tube([side, 0, 0], [0, sin(a) * (wheelRadius - 0.06), cos(a) * (wheelRadius - 0.06)],
                              radius: 0.0022, sides: 3))
        }
        return mesh
    }

    /// Chainring, crank arms and pedals, turning about the bottom bracket.
    static func crankMesh() -> WorldMesh {
        var mesh = WorldMesh()
        let turn = simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0]))
        mesh.append(WorldMesh.torus(major: 0.095, minor: 0.006, segments: 32, sides: 4).transformed(turn, offset: [0.045, 0, 0]))
        for side: Float in [-1, 1] {
            let end = SIMD3<Float>(side * 0.07, side * -crankLength, 0)
            mesh.append(.loft([[side * 0.05, 0, 0], end], radii: [[0.012, 0.02], [0.01, 0.014]], sides: 6))
            mesh.append(.box(end + SIMD3(side * 0.04, 0, 0), size: [0.07, 0.015, 0.08]))
        }
        return mesh
    }
}

// MARK: - Rider

extension RiderAvatar {
    nonisolated static let shoulder = SIMD3<Float>(0, 1.33, -0.19)
    nonisolated static let headCenter = SIMD3<Float>(0, 1.48, -0.36)

    /// Wraparound sunglasses across the eyes, from temple to temple.
    static func glassesMesh() -> WorldMesh {
        let path = [RiderBody.onHead(0.045, 0.012, -0.079), RiderBody.onHead(0.092, 0.01, -0.045), RiderBody.onHead(0.108, 0.01, 0),
                    RiderBody.onHead(0.092, 0.01, 0.045), RiderBody.onHead(0.045, 0.012, 0.079)]
        return .loft(path, radii: [[0.006, 0.014], [0.006, 0.02], [0.006, 0.021], [0.006, 0.02], [0.006, 0.014]], sides: 8)
    }

    /// Sculpting the rider takes a moment, so it starts in the background at launch rather than when a ride opens.
    nonisolated static func prewarm() {
        Task.detached(priority: .utility) {
            _ = RiderBody.meshes
            _ = RiderLimbs.thigh
            _ = RiderLimbs.shin
            _ = RiderLimbs.shoe
        }
    }
}
