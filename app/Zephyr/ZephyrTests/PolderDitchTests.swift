import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The polder's ditches hold water on the near tiles, on the terrain shader's lines.
struct PolderDitchTests {
    @Test func theDitchesHoldWater() throws {
        let map = WorldMap.aeolia
        // A near tile in the High Polder's fields.
        let key = TileKey(level: 0, x: Int(floor(-9000.0 / 256)), y: Int(floor(3000.0 / 256)))
        let water = TerrainTiles.ditches(key, map: map)
        #expect(water.triangleCount > 20)
        for p in water.positions {
            let x = Double(p.x), y = -Double(p.z)
            // Along the lines every 70 m east and 210 m north, just over the ground.
            let offLine = min(abs(x - (x / 70).rounded() * 70), abs(y - (y / 210).rounded() * 210))
            #expect(offLine < 1.8)
            #expect(abs(Double(p.y) - map.height(x: x, y: y)) < 0.3)
        }
        let hills = TileKey(level: 0, x: Int(floor(-3500.0 / 256)), y: Int(floor(500.0 / 256)))
        #expect(TerrainTiles.ditches(hills, map: map).triangleCount == 0, "none off the polder")
    }
}
