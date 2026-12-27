// Ride/Garage/GarageStage.swift
// Zephyr
//
// The Garage's turntable: the rider on their bike, dressed from their look, lit by Zephyr Ride's sky and sun, turning
// slowly on a disc of road.

import Foundation
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class GarageStage {
    let root = Entity()
    let camera = PerspectiveCamera()
    private(set) var avatar: RiderAvatar
    private let turntable = Entity()
    private let sun = DirectionalLight()
    /// Radians the rider has turned from facing front three-quarter on.
    private(set) var angle: Float = 0

    init(look: RiderLook) {
        avatar = RiderAvatar(kit: RiderAvatar.Kit(look: look))
        camera.camera.fieldOfViewInDegrees = 30
        camera.look(at: [0, 0.75, 0], from: [2.9, 1.45, -3.5], relativeTo: nil)
        sun.light.intensity = 7000
        sun.light.color = .init(Theme.World.sun)
        sun.shadow = DirectionalLightComponent.Shadow(shadowProjection: .automatic(maximumDistance: 6), depthBias: 2)
        sun.look(at: .zero, from: WorldMaterials.sunDirection * 10 + [0, 6, 0], relativeTo: nil)
        root.addChild(camera)
        root.addChild(sun)
        root.addChild(turntable)
        turntable.addChild(Self.disc())
        turntable.addChild(avatar.root)
        avatar.pedal(crank: 1.1, speed: 0, dt: 0)
        paintSky()
    }

    /// Re-dresses the rider when the look changes, keeping where the turntable has got to.
    func dress(_ look: RiderLook) {
        guard look != avatar.look else { return }
        avatar.root.removeFromParent()
        avatar = RiderAvatar(kit: RiderAvatar.Kit(look: look))
        avatar.pedal(crank: 1.1, speed: 0, dt: 0)
        turntable.addChild(avatar.root)
    }

    /// Turns the rider by `radians`: the slow spin each frame, or the rider dragging it round.
    func turn(by radians: Float) {
        angle += radians
        turntable.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
    }

    private static func disc() -> Entity {
        let disc = ModelEntity(mesh: .generateCylinder(height: 0.04, radius: 1.3),
                               materials: [SimpleMaterial(color: .init(Theme.World.paint(.road)), roughness: 0.8, isMetallic: false)])
        disc.position.y = -0.02
        return disc
    }

    private func paintSky() {
        let palette = SkyPainter.palette, sun = WorldMaterials.sunDirection
        Task.detached(priority: .userInitiated) {
            guard let image = SkyPainter.image(width: 512, height: 256, palette: palette, sun: sun) else { return }
            await MainActor.run { [weak self] in self?.light(with: image) }
        }
    }

    func light(with sky: CGImage) {
        guard let environment = try? EnvironmentResource(equirectangular: sky) else { return }
        root.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: WorldScene.skyLight + 0.6))
        root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
    }
}
