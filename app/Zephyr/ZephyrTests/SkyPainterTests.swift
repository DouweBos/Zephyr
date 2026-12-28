import Foundation
import simd
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's sky as Zephyr World's: its air's light, and cumulus by the weather, lit from the sun.
struct SkyPainterTests {
    private let sun = WorldMaterials.sunDirection

    @Test func theClearSkyIsDeepBlueOverheadAndPaleAtTheHorizon() {
        let up = SkyPainter.light([0, 1, 0], sun: sun, clouds: 0)
        let horizon = SkyPainter.light(simd_normalize([-sun.x, 0.02, -sun.z]), sun: sun, clouds: 0)
        #expect(up.z > up.x * 2)
        #expect(horizon.z / horizon.x < up.z / up.x)
        // As Zephyr World's AgX shows it: blue, not white or black.
        let shown = SkyAir.display(up)
        #expect(shown.z > 0.5 && shown.z > shown.x + 0.15)
    }

    /// Directions over the upper sky, away from the horizon.
    private var overhead: [SIMD3<Float>] {
        (0..<24).flatMap { a in (1...6).map { e in
            let az = Float(a) / 24 * 2 * .pi, el = Float(e) / 7 * .pi / 2
            return SIMD3(cos(az) * cos(el), sin(el), sin(az) * cos(el))
        } }
    }

    @Test func cumulusGrowWithTheClouds() {
        func cover(_ clouds: Float) -> Float {
            overhead.map { 1 - SkyPainter.cloud($0, sun: sun, clouds: clouds).w }.reduce(0, +) / Float(overhead.count)
        }
        #expect(cover(0) == 0)
        let fair = cover(0.12), broken = cover(0.5)
        #expect(fair > 0.03 && fair < 0.4)
        #expect(broken > fair * 1.5)
    }

    @Test func cloudsAreBrightTowardTheSunAndShadedAway() {
        func brightness(_ toward: Bool) -> Float {
            let flat = simd_normalize(SIMD2(sun.x, sun.z)) * (toward ? 1 : -1)
            let lit = (0..<40).compactMap { k -> Float? in
                let az = Float(k - 20) * 0.02, el = Float(0.25 + Double(k % 5) * 0.06)
                let d = SIMD2(flat.x * cos(az) - flat.y * sin(az), flat.x * sin(az) + flat.y * cos(az))
                let c = SkyPainter.cloud(SIMD3(d.x * cos(el), sin(el), d.y * cos(el)), sun: sun, clouds: 0.5)
                return c.w < 0.5 ? simd_dot(SIMD3(c.x, c.y, c.z), [0.3, 0.5, 0.2]) / (1 - c.w) : nil
            }
            return lit.isEmpty ? 0 : lit.reduce(0, +) / Float(lit.count)
        }
        #expect(brightness(true) > brightness(false) * 1.2)
    }

    @Test func overcastClosesIntoAGreyDeck() {
        for dir in overhead.prefix(12) {
            let c = SkyPainter.light(dir, sun: sun, clouds: 1)
            #expect(abs(c.x - c.z) < max(c.x, c.z) * 0.2)
        }
    }

    @MainActor @Test func theSunTakesZephyrWorldsColourAndTheDayItsBrightness() throws {
        func rgb(_ name: String) throws -> SIMD3<Float> {
            let a = try #require(WorldLinkTests.atmospheres.first { $0.0 == name }?.1)
            let c = WorldScene.keyColour(a).resolve(in: EnvironmentValues())
            return SIMD3(c.linearRed, c.linearGreen, c.linearBlue)
        }
        // Near white in the afternoon, amber at golden hour, as sky_light.gd's sun_colour.
        let afternoon = try rgb("afternoon"), golden = try rgb("golden")
        #expect(afternoon.z / afternoon.x > 0.6 && golden.z / golden.x < afternoon.z / afternoon.x)
        // Bright enough under RealityKit's tone mapping to read as Zephyr World's day; the moon stays as dim as before.
        #expect(WorldScene.sunLux >= 2 * WorldScene.moonLux)
    }
}
