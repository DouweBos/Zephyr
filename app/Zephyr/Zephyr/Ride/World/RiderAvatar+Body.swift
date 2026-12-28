// Ride/World/RiderAvatar+Body.swift
// Zephyr
//
// Near the camera a rider wears Zephyr World's body and rides its bike: the MakeHuman racer and make_bike.py's parts,
// baked lighter for the phone by world/tools/export_phone_rider.py, the skeleton posed by RiderPose from the app's own
// pedals. Without the models (or beyond `farDistance`) the app's sculpted rider draws instead.

import Foundation
import RealityKit
import SwiftUI
import ZephyrKit

extension RiderAvatar {
    /// Zephyr World's rider and bike on one avatar: the skinned body, the bike's parts on the app's pieces.
    struct Dressed {
        let body: ModelEntity
        var pose: RiderPose
        let parts: [Entity]
    }

    /// The models as loaded, cloned for each rider; nil when the app was built without them.
    private static var templates: [String: ModelEntity] = [:]
    nonisolated static let bodyCount = 4

    /// Each model's materials in its parts' order, as export_phone_rider.py wrote them.
    private static let materialNames: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "phone_models", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }()

    /// The model's mesh entity, its transform under the file's root kept (USD's z-up turn).
    static func template(_ name: String) -> ModelEntity? {
        if let cached = templates[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz"),
              let scene = try? Entity.load(contentsOf: url) else { return nil }
        let model = Self.firstModel(in: scene)
        guard let model else { return nil }
        let holder = ModelEntity()
        holder.name = name
        let placed = model.clone(recursive: false)
        placed.transform = Transform(matrix: model.transformMatrix(relativeTo: scene))
        holder.addChild(placed)
        templates[name] = holder
        return holder
    }

    private static func firstModel(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, model.model != nil { return model }
        for child in entity.children { if let found = firstModel(in: child) { return found } }
        return nil
    }

    /// Which of Zephyr World's bodies a build wears (bodies.json's order).
    static func bodyIndex(_ build: Build) -> Int {
        switch build {
        case .climber: 0
        case .rouleur: 1
        case .woman: 2
        case .sprinter: 3
        }
    }

    /// Dresses the avatar in Zephyr World's body and bike, if the app carries them.
    func dress(kit: Kit) -> Dressed? {
        let bodyName = "rider_\(Self.bodyIndex(build))"
        guard let holder = Self.template(bodyName)?.clone(recursive: true),
              let model = holder.children.first as? ModelEntity else { return nil }
        let surfaces = Self.surfaces(kit)
        paint(model, names: Self.materialNames[bodyName] ?? []) { Self.bodyMaterial($0, kit: kit, surfaces: surfaces) }
        // Baked in the rider's own space on their sized bike: the body piece's sizing is undone.
        let bodyPiece = pieces[0].entity
        holder.transform = Transform(matrix: bodyPiece.transformMatrix(relativeTo: root).inverse)
        bodyPiece.addChild(holder)
        guard let pose = RiderPose(model: model, base: model.transformMatrix(relativeTo: holder), size: frameScale) else {
            holder.removeFromParent()
            return nil
        }
        var parts = [holder]
        // As bike_model.gd hangs them: the frame on the body piece, wheels and crank on theirs, shoe and pedal on each shoe.
        let mounts = [("bike_frame", 0), ("bike_wheel_rear", 1), ("bike_wheel_front", 2), ("bike_crank", 3), ("bike_shoe", 6),
                      ("bike_pedal", 6), ("bike_shoe", 9), ("bike_pedal", 9)]
        for (name, piece) in mounts {
            guard let part = Self.template(name)?.clone(recursive: true), let model = part.children.first as? ModelEntity else { continue }
            paint(model, names: Self.materialNames[name] ?? []) { Self.bikeMaterial($0, kit: kit, surfaces: surfaces) }
            if name == "bike_pedal" { part.position = Self.pedalOffset }
            pieces[piece].entity.addChild(part)
            parts.append(part)
        }
        return Dressed(body: model, pose: pose, parts: parts)
    }

    /// Under the shoe, as bike_model.gd hangs the pedal.
    nonisolated static let pedalOffset = SIMD3<Float>(0, -0.053, -0.08)

    private func paint(_ model: ModelEntity, names: [String], _ material: (String) -> any RealityKit.Material) {
        guard var component = model.model else { return }
        let count = max(component.materials.count, names.count)
        component.materials = (0..<count).map { material($0 < names.count ? names[$0] : "") }
        model.model = component
    }

    static func bodyMaterial(_ name: String, kit: Kit, surfaces: [RiderCover: Surface]) -> any RealityKit.Material {
        let cover = name.replacingOccurrences(of: "kit_", with: "")
        if cover == "skin" { return skinMaterial(kit) }
        if cover.hasPrefix("hair_") || cover.hasPrefix("brows_") {
            return cardMaterial("rider_" + cover, tint: kit.hair)
        }
        switch cover {
        case "hair": return material(Surface(color: kit.hair.mix(with: .black, by: 0.35), roughness: 0.8))
        case "lens": return material(Surface(color: kit.lens, roughness: 0.06, metallic: 1, clearcoat: 1))
        case "frame": return material(Surface(color: Theme.World.tyre, roughness: 0.3))
        default:
            let surface = RiderCover.allCases.first { "\($0)" == cover }.flatMap { surfaces[$0] }
            return material(surface ?? Surface(color: kit.jersey, roughness: 0.6))
        }
    }

    static func bikeMaterial(_ name: String, kit: Kit, surfaces: [RiderCover: Surface]) -> any RealityKit.Material {
        let dark = Surface(color: Theme.World.tyre, roughness: 0.8)
        let metal = Surface(color: Theme.World.tyre, roughness: 0.3, metallic: 1)
        return switch name {
        case "bike_paint": material(Surface(color: kit.frame, roughness: 0.3, clearcoat: 1))
        case "bike_carbon", "bike_rim": material(Surface(color: Theme.World.tyre, roughness: 0.35, clearcoat: 0.6))
        case "bike_metal", "bike_chain", "bike_rotor", "bike_ring": material(metal)
        case "bike_bottle": material(Surface(color: kit.accent, roughness: 0.35))
        case "shoe_upper": material(surfaces[.shoe] ?? dark)
        case "shoe_accent": material(Surface(color: kit.accent, roughness: 0.45))
        default: material(dark)
        }
    }

    /// The photographed skin nearest the rider's tone, tinted to it with its face map's marks (rider_body.gd's skin).
    static func skinMaterial(_ kit: Kit) -> any RealityKit.Material {
        let female = kit.build == .woman
        let c = kit.skin.resolve(in: EnvironmentValues())
        func srgb(_ v: Float) -> Float { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        let wanted = SIMD3(srgb(c.red), srgb(c.green), srgb(c.blue))
        let pick = skins.filter { $0.female == female }
            .min { abs(luminance($0.mean) - luminance(wanted)) < abs(luminance($1.mean) - luminance(wanted)) }
        var material = PhysicallyBasedMaterial()
        material.roughness = 0.55
        let hair = kit.hair.resolve(in: EnvironmentValues())
        let marks = RiderSkin.Marks(face: bodyIndex(kit.build), stubble: female ? 0 : RiderSkin.stubble(kit.index),
                                    stubbleColour: SIMD3(srgb(hair.red), srgb(hair.green), srgb(hair.blue)) * 0.4)
        // skins.json's means are sRGB, as the photographs are.
        guard let pick, let texture = RiderSkin.texture(pick.name, tint: wanted / pick.mean, marks: marks) else {
            material.baseColor = .init(tint: .init(kit.skin))
            return material
        }
        material.baseColor = .init(texture: .init(texture))
        return material
    }

    /// Hair and brow cards: a texture's alpha cut out, tinted to the rider's hair.
    static func cardMaterial(_ name: String, tint: Color) -> any RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.roughness = 0.75
        material.faceCulling = .none
        material.opacityThreshold = 0.4
        if let texture = texture(name, ext: "png") {
            material.baseColor = .init(tint: .init(tint), texture: .init(texture))
            material.blending = .transparent(opacity: .init(texture: .init(texture)))
        } else {
            material.baseColor = .init(tint: .init(tint))
        }
        return material
    }

    private static var textures: [String: TextureResource] = [:]

    private static func texture(_ name: String, ext: String) -> TextureResource? {
        if let cached = textures[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let texture = try? TextureResource.load(contentsOf: url, withName: name) else { return nil }
        textures[name] = texture
        return texture
    }

    /// skins.json: each photographed skin's mean colour.
    private struct Skin {
        let name: String, female: Bool, mean: SIMD3<Float>
    }

    private static let skins = [
        Skin(name: "young_caucasian_male", female: false, mean: [0.8757, 0.669, 0.5486]),
        Skin(name: "young_asian_male", female: false, mean: [0.7956, 0.6379, 0.5446]),
        Skin(name: "middleage_african_male", female: false, mean: [0.3958, 0.2434, 0.1646]),
        Skin(name: "young_caucasian_female", female: true, mean: [0.8274, 0.6554, 0.5489]),
        Skin(name: "young_african_female", female: true, mean: [0.4191, 0.2462, 0.1746])
    ]

    private static func luminance(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
}
