// Ride/World/RiderAvatar.swift
// Zephyr
//
// The rider and their bike, modelled from smooth shapes: a road frame with spoked wheels and drop bars, and a rider in
// jersey, bibs, socks and helmet whose legs turn the cranks. Local axes: -z forward, +y up, x to the right.

import Foundation
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class RiderAvatar {
    let root = Entity()
    private var thighs: [Entity] = []
    private var shins: [Entity] = []
    private var shoes: [Entity] = []
    private var wheels: [Entity] = []
    private let crankArm = Entity()
    /// A red rear light on the seatpost, lit with the lamps; it only glows, so it doesn't redden the rider's legs.
    private let rearLight = ModelEntity(mesh: .generateSphere(radius: 0.024),
                                        materials: [UnlitMaterial(color: .init(Theme.World.rearLight))])
    private var wheelAngle: Float = 0
    /// Zephyr World's body and bike, worn near the camera when the app carries them.
    var dressed: Dressed?
    /// The body piece where it rests, and the swing of the whole bike under a standing rider this frame.
    private var bodyRest = Transform()
    private(set) var rock = matrix_identity_float4x4

    // The bike's geometry, metres.
    nonisolated static let wheelRadius: Float = 0.34
    nonisolated static let rearAxle = SIMD3<Float>(0, 0.34, 0.5)
    nonisolated static let frontAxle = SIMD3<Float>(0, 0.34, -0.5)
    nonisolated static let bottomBracket = SIMD3<Float>(0, 0.27, 0.09)
    nonisolated static let seatCluster = SIMD3<Float>(0, 0.76, 0.225)
    // A 56 cm road frame: 39 cm reach, 57 cm stack, 73 degree head tube.
    nonisolated static let headTop = SIMD3<Float>(0, 0.84, -0.30)
    nonisolated static let headBottom = SIMD3<Float>(0, 0.687, -0.347)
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
        var helmet = Theme.World.helmet
        var lens = Theme.World.tyre
        var socks = Theme.World.helmet
        var shoes = Theme.World.helmet
        /// Which of the riders' builds this is (`Build`), and so the size of their bike.
        var build = Build.climber
        /// The rider's place in Zephyr World's bunch (you first), which picks how much stubble a man wears.
        var index = 0
        /// The Garage's choices this kit was dressed from, for renderers that print designs of their own (Zephyr World).
        var look: RiderLook?
    }

    /// The bunch's builds, as Zephyr World's bodies are made; each rides a bike scaled to their legs from the 56 cm
    /// frame the climber fits.
    typealias Build = RiderLook.Build

    /// Frame sizes scale about this point, the axles' height over the middle of the wheelbase, so the wheels stay
    /// 700c on the road and only the frame, cockpit, cranks and rider grow or shrink.
    nonisolated static let sizePivot = SIMD3<Float>(0, wheelRadius, 0)

    let build: Build
    let look: RiderLook?
    var frameScale: Float { build.frameScale }

    /// A point on the 56 cm bike moved to where it is on this rider's.
    func sized(_ point: SIMD3<Float>) -> SIMD3<Float> {
        Self.sizePivot + (point - Self.sizePivot) * frameScale
    }

    /// What a part is made of, for renderers with materials of their own (Zephyr World).
    enum Finish: UInt8 {
        case plain, jersey, lycra, skin, rubber, paint, metal, lens
    }

    /// How a part is painted: kept as data so Zephyr World can paint it too.
    struct Surface {
        var color: Color
        var roughness: Float
        var metallic: Float = 0
        var clearcoat: Float = 0
        /// Fabric's soft rim of light.
        var sheen = false
        var finish = Finish.plain
        /// What part of the kit or body it is, for renderers that dress a rider of their own.
        var cover: RiderCover?
    }

    /// A rigid piece of the rider or bike: the entity that moves and the meshes it carries.
    struct Piece {
        let entity: Entity
        let parts: [(WorldMesh, Surface)]
    }

    /// Body and frame, the wheels, the cranks, then thigh, shin and shoe for each leg.
    private(set) var pieces: [Piece] = []

    init(kit: Kit = Kit()) {
        build = kit.build
        look = kit.look
        let frame = Surface(color: kit.frame, roughness: 0.35, clearcoat: 1, finish: .paint)
        let dark = Surface(color: Theme.World.tyre, roughness: 0.85, finish: .rubber)
        let metal = Surface(color: Theme.World.tyre, roughness: 0.3, metallic: 1, finish: .metal)
        let lens = Surface(color: kit.lens, roughness: 0.12, metallic: 1, finish: .lens)
        let bottle = Surface(color: kit.accent, roughness: 0.35)
        let covers = Self.surfaces(kit)

        // Everything that doesn't move on its own is one entity: RealityKit's per-frame cost grows with entities.
        let body = [(Self.frameMesh(), frame), (Self.cockpitMesh(), dark), (Self.glassesMesh(), lens), (Self.drivetrain(), metal),
                    (Self.bottle(), bottle)] + Self.covered(RiderBody.meshes, covers)
        let bodyPiece = add(body, Self.model(body))
        bodyPiece.position = Self.sizePivot * (1 - frameScale)
        bodyPiece.scale = SIMD3(repeating: frameScale)
        rearLight.position = Self.rearLightPosition
        rearLight.components.set(DynamicLightShadowComponent(castsShadow: false))
        rearLight.isEnabled = false
        bodyPiece.addChild(rearLight)
        let wheel = [(Self.tyreMesh(), dark), (Self.rimAndSpokes(), metal), (Self.rotor(), metal)]
        for (axle, parts) in [(Self.rearAxle, wheel + [(Self.cassette(), metal)]), (Self.frontAxle, wheel)] {
            let entity = add(parts, Self.model(parts))
            entity.position = sized(axle)
            wheels.append(entity)
        }
        let crank = [(Self.crankMesh(), metal)]
        crankArm.addChild(Self.model(crank))
        crankArm.position = sized(Self.bottomBracket)
        crankArm.scale = SIMD3(repeating: frameScale)
        add(crank, crankArm)
        let thigh = Self.covered(RiderLimbs.thigh, covers), shin = Self.covered(RiderLimbs.shin, covers)
        let shoe = Self.covered(RiderLimbs.shoe, covers)
        let models = [thigh, shin, shoe].map(Self.model)
        for _ in 0..<2 {
            thighs.append(add(thigh, models[0].clone(recursive: false)))
            shins.append(add(shin, models[1].clone(recursive: false)))
            shoes.append(add(shoe, models[2].clone(recursive: false)))
        }
        bodyRest = bodyPiece.transform
        dressed = dress(kit: kit)
        showDetail()
        pedal(crank: 0, speed: 0, dt: 0)
    }

    /// Each piece's transform in world space as if the bike didn't swing, for Zephyr World, which swings it itself.
    var linkPieces: [simd_float4x4] {
        let unrock = root.transformMatrix(relativeTo: nil) * rock.inverse
        return pieces.map { unrock * $0.entity.transformMatrix(relativeTo: root) }
    }

    @discardableResult
    private func add(_ parts: [(WorldMesh, Surface)], _ entity: Entity) -> Entity {
        root.addChild(entity)
        let index = pieces.count
        pieces.append(Piece(entity: entity, parts: parts))
        let shown = parts.filter { !$0.0.isEmpty }
        if let model = (entity as? ModelEntity) ?? entity.children.first(where: { $0 is ModelEntity }) as? ModelEntity,
           let near = model.model?.mesh {
            details.append(Detail(model: model, near: near, nearMaterials: model.model?.materials ?? [],
                                  far: Self.farMesh(index, shown.map(\.0), firstSlot: farColours.count)))
            farColours += shown.map(\.1.color)
        }
        return entity
    }

    /// Each piece's model with its full mesh and materials, and its distant mesh.
    struct Detail {
        let model: ModelEntity, near: MeshResource, nearMaterials: [any RealityKit.Material], far: MeshResource
    }
    var details: [Detail] = []
    /// Every part's colour in order, one texel each of the distant rider's single material.
    var farColours: [Color] = []
    var farMaterial: (any RealityKit.Material)?
    private(set) var isNear = true

    /// Swaps every piece to its full meshes and materials (or Zephyr World's body and bike), or to one clustered mesh
    /// painted from a strip of colours.
    func detail(near: Bool) {
        guard near != isNear else { return }
        isNear = near
        showDetail()
    }

    private func showDetail() {
        let far = isNear ? nil : (farMaterial ?? makeFarMaterial())
        for d in details {
            if isNear, dressed != nil {
                d.model.model = nil
            } else {
                d.model.model = ModelComponent(mesh: isNear ? d.near : d.far, materials: far.map { [$0] } ?? d.nearMaterials)
            }
        }
        dressed?.parts.forEach { $0.isEnabled = isNear }
    }

    /// Fabric has sheen, the helmet and shoes a lacquered shell.
    static func surfaces(_ kit: Kit) -> [RiderCover: Surface] {
        let strap = Surface(color: Theme.World.bibs, roughness: 0.6, finish: .lycra)
        let rubber = Surface(color: Theme.World.tyre, roughness: 0.7, finish: .rubber)
        return [
            .jersey: Surface(color: kit.jersey, roughness: 0.68, sheen: true, finish: .jersey),
            .accent: Surface(color: kit.accent, roughness: 0.62, sheen: true, finish: .jersey),
            .gripper: Surface(color: kit.accent, roughness: 0.45),
            .bibs: Surface(color: Theme.World.bibs, roughness: 0.48, sheen: true, finish: .lycra),
            .skin: Surface(color: kit.skin, roughness: 0.55, finish: .skin),
            .hair: Surface(color: kit.hair, roughness: 0.75, sheen: true),
            .glove: strap, .strap: strap,
            .sock: Surface(color: kit.socks, roughness: 0.85, sheen: true, finish: .jersey),
            .shoe: Surface(color: kit.shoes, roughness: 0.3, clearcoat: 0.8, finish: .paint),
            .sole: rubber, .vent: rubber,
            .helmet: Surface(color: kit.helmet, roughness: 0.25, clearcoat: 1, finish: .paint)
        ]
    }

    static func covered(_ meshes: [RiderCover: WorldMesh], _ surfaces: [RiderCover: Surface]) -> [(WorldMesh, Surface)] {
        RiderCover.allCases.compactMap { cover in
            meshes[cover].flatMap { mesh in
                surfaces[cover].map { surface in
                    var surface = surface
                    surface.cover = cover
                    return (mesh, surface)
                }
            }
        }
    }

    /// One entity, one mesh part per material.
    static func model(_ parts: [(WorldMesh, Surface)]) -> ModelEntity {
        let parts = parts.filter { !$0.0.isEmpty }
        let descriptors = parts.enumerated().map { i, part in part.0.descriptor(named: "part", material: UInt32(i)) }
        let mesh = (try? MeshResource.generate(from: descriptors)) ?? .generateBox(size: 0.01)
        return ModelEntity(mesh: mesh, materials: parts.map { material($0.1) })
    }

    static func material(_ surface: Surface) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if surface.sheen { material.sheen = .init(tint: .init(surface.color.mix(with: Theme.World.helmet, by: 0.5))) }
        material.baseColor = .init(tint: .init(surface.color))
        material.roughness = .init(floatLiteral: surface.roughness)
        material.metallic = .init(floatLiteral: surface.metallic)
        material.clearcoat = .init(floatLiteral: surface.clearcoat)
        return material
    }

    /// Under the saddle, on the back of the seatpost.
    nonisolated static let rearLightPosition = SIMD3<Float>(0, 0.86, 0.29)

    /// Turns the rear light on from dusk to dawn (`lights` 0 by day, 1 at night).
    func light(_ lights: Float) {
        rearLight.isEnabled = lights > 0.05
    }

    /// Rolls rider and bike about the line the tyres touch the road along, `angle` radians to the left; after `look(at:)`.
    func lean(_ angle: Double) {
        root.orientation *= simd_quatf(angle: Float(angle), axis: [0, 0, 1])
    }

    /// Turns the cranks and the wheels; the legs follow the pedals with a two-bone knee bent forward. Out of the saddle
    /// (`standing`, `sprint` from 0 to 1) the bike swings under the rider, and a dressed rider's body follows the pedals.
    func pedal(crank: Float, speed: Float, dt: Float, standing: Float = 0, sprint: Float = 0) {
        var legs: [RiderPose.Leg] = []
        wheelAngle -= speed / Self.wheelRadius * dt
        for (wheel, axle) in zip(wheels, [Self.rearAxle, Self.frontAxle]) {
            wheel.transform = Transform(rotation: simd_quatf(angle: wheelAngle, axis: [1, 0, 0]), translation: sized(axle))
        }
        crankArm.transform = Transform(scale: SIMD3(repeating: frameScale), rotation: simd_quatf(angle: -crank, axis: [1, 0, 0]),
                                       translation: sized(Self.bottomBracket))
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
            thighs[leg].look(at: sized(knee), from: sized(hip), relativeTo: root)
            shins[leg].look(at: sized(ankle), from: sized(knee), relativeTo: root)
            shoes[leg].position = sized(pedalPoint + SIMD3(0, 0.03, 0))
            shoes[leg].orientation = simd_quatf(angle: 0.25 - 0.2 * sin(angle), axis: [1, 0, 0])
            for piece in [thighs[leg], shins[leg], shoes[leg]] { piece.scale = SIMD3(repeating: frameScale) }
            legs.append(.init(hip: sized(hip), knee: sized(knee), ankle: sized(ankle), toe: shoes[leg].orientation.act([0, -0.26, -0.966])))
        }
        let roll = RiderPose.roll(crank: crank, standing: standing, sprint: sprint)
        rock = simd_float4x4(simd_quatf(angle: roll, axis: [0, 0, 1]))
        pieces[0].entity.transform = bodyRest
        for piece in pieces { piece.entity.transform = Transform(matrix: rock * piece.entity.transform.matrix) }
        if isNear { dressed?.pose.pose(crank: crank, standing: standing, sprint: sprint, roll: roll, legs: legs) }
    }
}

// MARK: - Bike

extension RiderAvatar {
    static func frameMesh() -> WorldMesh {
        var mesh = WorldMesh()
        let bb = bottomBracket, seat = seatCluster
        // A modern road frame: sloping top tube, oversized down tube flaring into a tapered head tube.
        mesh.append(.loft([bb + SIMD3(0, 0.01, -0.02), headBottom + SIMD3(0, 0.02, 0)], radii: [[0.03, 0.036], [0.024, 0.032]]))
        mesh.append(.loft([seat + SIMD3(0, 0.01, -0.004), headTop + SIMD3(0, -0.02, 0)], radii: [[0.019, 0.022], [0.022, 0.027]]))
        mesh.append(.loft([bb, seat + SIMD3(0, 0.03, 0.009)], radii: [[0.03, 0.026], [0.02, 0.022]]))
        mesh.append(.loft([headBottom + SIMD3(0, -0.02, -0.005), headTop + SIMD3(0, 0.02, 0.005)],
                          radii: [[0.03, 0.03], [0.023, 0.023]]))
        for side: Float in [-1, 1] {
            let dropout = rearAxle + SIMD3(side * 0.06, 0, 0)
            mesh.append(.loft([bb + SIMD3(side * 0.035, 0, 0), dropout], radii: [[0.013, 0.02], [0.009, 0.011]], sides: 8))
            mesh.append(.loft([seat + SIMD3(side * 0.02, -0.03, 0.01), dropout], radii: [[0.01, 0.01], [0.008, 0.008]], sides: 8))
            let fork = frontAxle + SIMD3(side * 0.05, 0, 0)
            let crown = headBottom + SIMD3(side * 0.035, -0.02, 0)
            mesh.append(.loft([crown, crown + (fork - crown) * 0.55 + SIMD3(0, 0, -0.015), fork],
                              radii: [[0.016, 0.02], [0.012, 0.015], [0.008, 0.009]], sides: 8))
        }
        mesh.append(.tube(seat, saddle - SIMD3(0, 0.03, 0), radius: 0.014))
        // Stem.
        mesh.append(.tube(headTop + SIMD3(0, 0.02, 0), headTop + SIMD3(0, 0.035, -0.09), radius: 0.016))
        return mesh
    }

    // The sit bones rest on it, about 8 cm below the hip joint.
    nonisolated static let saddle = SIMD3<Float>(0, 0.92, 0.3)

    /// Bars with drops and hoods, taped dark, and the saddle: wide where the rider sits, a long narrow nose.
    static func cockpitMesh() -> WorldMesh {
        var mesh = WorldMesh()
        mesh.append(.loft([saddle + SIMD3(0, 0.004, 0.09), saddle + SIMD3(0, -0.004, 0.04), saddle + SIMD3(0, -0.006, -0.05),
                           saddle + SIMD3(0, 0.002, -0.15)],
                          radii: [[0.068, 0.016], [0.06, 0.018], [0.03, 0.016], [0.016, 0.013]], up: [0, 1, 0]))
        let clamp = headTop + SIMD3(0, 0.035, -0.09)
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
        // A 45 mm carbon rim: two sections stacked into a deep profile.
        mesh.append(WorldMesh.torus(major: wheelRadius - 0.04, minor: 0.016, segments: 48, sides: 8), transform: turn)
        mesh.append(WorldMesh.torus(major: wheelRadius - 0.06, minor: 0.013, segments: 48, sides: 8), transform: turn)
        mesh.append(.tube([-0.05, 0, 0], [0.05, 0, 0], radius: 0.02, sides: 8))
        for k in 0..<20 {
            let a = Float(k) / 20 * 2 * .pi
            let side: Float = k % 2 == 0 ? -0.035 : 0.035
            mesh.append(.tube([side, 0, 0], [0, sin(a) * (wheelRadius - 0.07), cos(a) * (wheelRadius - 0.07)],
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

extension RiderAvatar.Build {
    /// Matches make_rider.py's SIZES: inseam over the climber's (89 cm hip to ankle) puts the woman and sprinter on 54s
    /// and the rouleur on a 59.
    var frameScale: Float {
        switch self {
        case .climber: 1
        case .rouleur: 1.05
        case .woman: 0.96
        case .sprinter: 0.965
        }
    }
}

extension RiderAvatar.Kit {
    /// The rider's own kit, from their Garage look.
    init(look: RiderLook) {
        self.init(jersey: Theme.World.kit(look.jersey), accent: Theme.World.kit(look.accent), skin: Theme.World.skin(look.skin),
                  hair: Theme.World.hair(look.hair), frame: Theme.World.kit(look.frame), helmet: Theme.World.kit(look.helmet),
                  lens: Theme.World.lens(look.lens), socks: Theme.World.kit(look.socks), shoes: Theme.World.kit(look.shoes),
                  build: look.build, look: look)
    }
}
