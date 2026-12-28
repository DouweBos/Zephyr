// Ride/World/RiderAvatar+Detail.swift
// Zephyr
//
// Riders far from the camera: each piece one clustered mesh about a tenth the size, every part painted from a strip of
// the rider's colours, so a distant rider is a dozen draw calls instead of forty.

import RealityKit
import SwiftUI

extension RiderAvatar {
    /// Beyond this from the camera a rider draws from its distant meshes (Pack.fade picks).
    nonisolated static let farDistance: Float = 14
    /// Texels in the colour strip; a rider has about forty parts.
    nonisolated static let farSlots = 64

    /// The distant meshes, built once per piece: every rider's pieces share their shapes and part order.
    private static var farMeshes: [Int: MeshResource] = [:]

    static func farMesh(_ index: Int, _ meshes: [WorldMesh], firstSlot: Int) -> MeshResource {
        if let cached = farMeshes[index] { return cached }
        var merged = WorldMesh()
        for (i, mesh) in meshes.enumerated() {
            let far = mesh.clustered(cell: 0.025)
            let u = (Float(firstSlot + i) + 0.5) / Float(farSlots)
            merged.append(far.isEmpty ? mesh : far) { _ in SIMD2(u, 0.5) }
        }
        let mesh = merged.resource(named: "rider-far") ?? .generateBox(size: 0.01)
        farMeshes[index] = mesh
        return mesh
    }

    func makeFarMaterial() -> any RealityKit.Material {
        var bytes = [UInt8](repeating: 255, count: Self.farSlots * 4)
        for (k, colour) in farColours.prefix(Self.farSlots).enumerated() {
            let c = colour.resolve(in: EnvironmentValues())
            for (j, v) in [c.red, c.green, c.blue].enumerated() { bytes[k * 4 + j] = UInt8(max(0, min(255, v * 255))) }
        }
        var material = PhysicallyBasedMaterial()
        material.roughness = 0.6
        if let image = WorldMaterials.rgbaImageNonisolated(bytes, width: Self.farSlots, height: 1),
           let texture = try? TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .none)) {
            material.baseColor = .init(texture: .init(texture))
        }
        farMaterial = material
        return material
    }
}
