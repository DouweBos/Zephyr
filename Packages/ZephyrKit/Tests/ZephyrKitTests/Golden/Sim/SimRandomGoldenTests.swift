import Foundation
import Testing
@testable import ZephyrKit

/// Swift's random draws from `SeededRandom`, which the Rust `rng` module repeats bit for bit.
@Suite struct SimRandomGoldenTests {
  @Test func draws() throws {
    let cases = [1, 42, 0xB4EA_CA11, 0x5EED_0007].map { (seed: UInt64) in
      var r = SeededRandom(seed: seed)
      var out: [[String: AnyEncodable]] = []
      for k in 0..<40 {
        switch k % 7 {
        case 0: out.append(goldenObject(["closed": Double.random(in: 240...720, using: &r)]))
        case 1: out.append(goldenObject(["halfOpen": Double.random(in: -3..<2.5, using: &r)]))
        case 2: out.append(goldenObject(["int": Int.random(in: 4...9, using: &r)]))
        case 3: out.append(goldenObject(["intHalfOpen": Int.random(in: 0..<24, using: &r)]))
        case 4: out.append(goldenObject(["bool": Bool.random(using: &r)]))
        case 5: out.append(goldenObject(["shuffled": Array(0..<24).shuffled(using: &r)]))
        default: out.append(goldenObject(["next": String(r.next())]))
        }
      }
      return Golden.Case("seed-\(seed)", input: String(seed), output: out)
    }
    try SimGolden.check("random", cases)
  }
}
