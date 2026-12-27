// Ride/World/NameTags.swift
// Zephyr
//
// Names over the riders round you, as Zwift shows them: each rider's name and w/kg floating over their head, turned to
// the camera, fading out with distance so a bunch never turns into a wall of labels. Both worlds use the same fade.

import Foundation
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class NameTags {
    let root = Entity()
    private var tags: [Entity] = []
    private var shownText: [String] = []
    /// How far each tag has eased into view clear of the nearer ones (0 hidden behind them, 1 shown).
    private var clarity: [Float] = []
    private var lastText = Date.distantPast

    /// Over the helmet, clear of a rider standing on the pedals.
    static let height: Float = 2.0
    /// The distance a tag is drawn at its true size: nearer it shrinks, further it grows, so it reads the same.
    static let sizedAt: Float = 8
    /// Fully shown between these camera distances in metres, fading in from the near end's first metre (riders that
    /// close are fading out themselves, Pack.fadeRange) and out to the far end's.
    static let shown: ClosedRange<Float> = 4...18
    static let fadeOut: Float = 22

    static func opacity(atCameraDistance distance: Float) -> Float {
        let near = min(max(distance - (shown.lowerBound - 1), 0), 1)
        let far = min(max((shown.upperBound + fadeOut - distance) / fadeOut, 0), 1)
        let t = min(near, far)
        return t * t * (3 - 2 * t)
    }

    /// What a tag reads: the name, then the w/kg to a tenth.
    static func text(_ rider: GroupRider) -> String {
        "\(rider.name)\n\(String(format: "%.1f", rider.wattsPerKg)) w/kg"
    }

    /// A tag's footprint on screen, in tangents of the angle off the camera's axis (about 1.5 m by 0.45 m at 10 m).
    static let footprint = SIMD2<Float>(0.15, 0.055)

    /// Of tags at these screen positions (nearest rider first; nil off screen), the ones clear of every nearer tag
    /// shown: a bunch strung out ahead shows its nearest names rather than a stack of them.
    static func uncluttered(_ screen: [SIMD2<Float>?]) -> [Bool] {
        var placed: [SIMD2<Float>] = []
        return screen.map { point in
            guard let point, !placed.contains(where: { abs($0.x - point.x) < footprint.x && abs($0.y - point.y) < footprint.y })
            else { return false }
            placed.append(point)
            return true
        }
    }

    /// Moves each bot's tag over their head, fades it by distance and out of the way of nearer ones; the text changes at
    /// most once a second, as the HUD's numbers do.
    func update(group: GroupRide, avatars: [RiderAvatar], camera: simd_float4x4, shown: Bool, dt: Float) {
        root.isEnabled = shown
        guard shown else { return }
        let refresh = Date.now.timeIntervalSince(lastText) >= 1
        if refresh { lastText = .now }
        let eye = SIMD3(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z), view = camera.inverse
        let bots = Array(group.bots.prefix(avatars.count))
        while tags.count < bots.count { add() }
        let heads = bots.indices.map { avatars[$0].root.position(relativeTo: nil) + SIMD3(0, Self.height, 0) }
        let fades = heads.map { Self.opacity(atCameraDistance: simd_distance($0, eye)) }
        let order = heads.indices.sorted { simd_distance(heads[$0], eye) < simd_distance(heads[$1], eye) }
        let clear = Self.uncluttered(order.map { k -> SIMD2<Float>? in
            let p = view * SIMD4(heads[k], 1)
            return fades[k] > 0.01 && p.z < -0.1 ? SIMD2(p.x / -p.z, p.y / -p.z) : nil
        })
        for (rank, k) in order.enumerated() {
            clarity[k] += ((clear[rank] ? 1 : 0) - clarity[k]) * min(1, dt * 8)
            let distance = simd_distance(heads[k], eye)
            tags[k].position = heads[k]
            // About the same size on screen from 4 m to 24 m, as Zephyr World's fixed-size labels are.
            tags[k].scale = SIMD3(repeating: min(max(distance / Self.sizedAt, 0.5), 3))
            let opacity = fades[k] * clarity[k]
            tags[k].isEnabled = opacity > 0.01
            tags[k].components.set(OpacityComponent(opacity: opacity))
            let text = Self.text(bots[k])
            if (refresh || shownText[k].isEmpty) && text != shownText[k], tags[k].isEnabled {
                shownText[k] = text
                Self.letter(tags[k], text)
            }
        }
    }

    private func add() {
        let tag = Entity()
        tag.components.set(BillboardComponent())
        tag.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(tag)
        tags.append(tag)
        shownText.append("")
        clarity.append(1)
    }

    /// White lettering on a dark plate, unlit so it reads in shade and sun alike, centred over the rider.
    static func letter(_ tag: Entity, _ text: String) {
        tag.children.removeAll()
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.001, font: .systemFont(ofSize: 0.15, weight: .semibold),
                                             containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail)
        let bounds = mesh.bounds
        let letters = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .init(Theme.World.signWhite))])
        letters.position = SIMD3(-bounds.center.x, -bounds.center.y, 0.002)
        let size = SIMD2(bounds.extents.x + 0.14, bounds.extents.y + 0.08)
        var plate = UnlitMaterial(color: .init(Theme.World.cover))
        plate.blending = .transparent(opacity: 0.55)
        let backing = ModelEntity(mesh: .generatePlane(width: size.x, height: size.y, cornerRadius: 0.06), materials: [plate])
        tag.addChild(backing)
        tag.addChild(letters)
    }
}
