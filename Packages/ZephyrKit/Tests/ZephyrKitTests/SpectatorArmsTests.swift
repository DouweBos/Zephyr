import Foundation
import simd
import Testing

/// The ride engine's spectators bend their arms as people do: life.wgsl's gesture table posed on every build's real
/// shoulder, elbow and hand (make_people.py's people.json), the way the shader poses them.
struct SpectatorArmsTests {
  static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../..").standardizedFileURL
  static let world = repo.appendingPathComponent("world")

  struct Build: Decodable {
    let shoulder: [Double]
    let arm: Double
    let elbow: [Double]
    let hand: [Double]
  }

  /// The shader's ARMS table: 14 numbers per arm, right then left for each gesture, then the arm at rest.
  static func table() throws -> [[Double]] {
    let source = try String(contentsOf: repo.appendingPathComponent("ride-engine/crates/render/src/shaders/life.wgsl"), encoding: .utf8)
    let start = try #require(source.range(of: "const ARMS")), end = try #require(source.range(of: ");", range: start.upperBound..<source.endIndex))
    let body = source[start.upperBound..<end.lowerBound].split(separator: "\n").dropFirst()
      .map { $0.split(separator: "/").first.map(String.init) ?? "" }.joined(separator: " ")
    let numbers = body.split(whereSeparator: { ", \t".contains($0) }).compactMap { Double($0) }
    #expect(numbers.count % 14 == 0)
    return stride(from: 0, to: numbers.count, by: 14).map { Array(numbers[$0..<$0 + 14]) }
  }

  static func builds() throws -> [Build] {
    try JSONDecoder().decode([Build].self, from: Data(contentsOf: world.appendingPathComponent("assets/generated/life/people.json")))
  }

  static func rx(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[1, 0, 0], [0, cos(a), -sin(a)], [0, sin(a), cos(a)]]) }
  static func ry(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), 0, sin(a)], [0, 1, 0], [-sin(a), 0, cos(a)]]) }
  static func rz(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), -sin(a), 0], [sin(a), cos(a), 0], [0, 0, 1]]) }
  static func turn(_ axis: SIMD3<Double>, _ a: Double) -> simd_double3x3 { simd_double3x3(simd_quatd(angle: a, axis: axis)) }

  /// An arm as the shader poses it: the elbow, the wrist and the fingertips, and the elbow's bend.
  static func pose(_ build: Build, _ row: [Double], side: Double, excite: Double, beat: Double)
    -> (elbow: SIMD3<Double>, hand: SIMD3<Double>, tip: SIMD3<Double>, bend: Double) {
    func mirrored(_ p: [Double]) -> SIMD3<Double> { SIMD3(p[0] * side, p[1], p[2]) }
    let shoulder = SIMD3(build.shoulder[0] * side, build.shoulder[1], -build.shoulder[2])
    let elbow = mirrored(build.elbow), hand = mirrored(build.hand), tip = elbow + (hand - elbow) * 1.25
    func mix(_ i: Int) -> Double { row[i] + (row[i + 1] - row[i]) * excite }
    let swing = beat * (0.3 + 0.7 * excite)
    let bend = mix(7) + swing * row[13]
    let upper = simd_normalize(elbow - shoulder), hinge = simd_normalize(SIMD3(-upper.y, upper.x, 0))
    let e = turn(hinge, min(2.4, max(0, bend)))
    let s = rz(side * (mix(4) + swing * row[12])) * ry(side * (mix(2) + swing * row[11])) * rx(mix(0) + swing * row[10])
      * turn(upper, side * row[6])
    func place(_ p: SIMD3<Double>) -> SIMD3<Double> { shoulder + s * (elbow + e * (p - elbow) - shoulder) }
    return (place(elbow), place(hand), place(tip), bend)
  }

  @Test func elbowsBendForwardWithinWhatAnElbowDoes() throws {
    let rows = try Self.table()
    #expect(rows.count == 15)
    for row in rows {
      for excite in [0.0, 0.5, 1.0] {
        for beat in [-1.0, 0, 1] {
          let bend = row[7] + (row[8] - row[7]) * excite + beat * (0.3 + 0.7 * excite) * row[13]
          // Never straighter than the modelled stand, never past 2.4 rad (about 140 degrees) of flexion.
          #expect(bend >= 0 && bend <= 2.4, "an elbow bent \(bend) rad")
        }
      }
    }
  }

  @Test func handsAndForearmsStayOutsideTheBody() throws {
    let rows = try Self.table(), builds = try Self.builds()
    #expect(builds.count == 8)
    for (b, build) in builds.enumerated() {
      let scale = build.arm / 0.56, top = build.shoulder[1]
      for (r, row) in rows.enumerated() {
        let side = r < 14 && r % 2 == 1 ? -1.0 : 1.0
        for excite in [0.0, 0.5, 1.0] {
          for beat in stride(from: -1.0, through: 1, by: 0.25) {
            let arm = Self.pose(build, row, side: side, excite: excite, beat: beat)
            for t in stride(from: 0.3, through: 1, by: 0.1) {
              let p = arm.elbow + (arm.tip - arm.elbow) * t
              // The chest and belly: inside the shoulders, a body's depth front to back, from the hips to the neck.
              let inChest = abs(p.x) < build.shoulder[0] * 0.75 && abs(p.z + 0.02) < 0.09 * scale
                && p.y < top - 0.06 && p.y > top - 0.55 * scale
              let inHead = simd_length(p - SIMD3(0, top + 0.2 * scale, 0)) < 0.09 * scale
              #expect(!inChest && !inHead, "build \(b), arm \(r): forearm through the body at \(p)")
            }
          }
        }
      }
    }
  }

  @Test func clappingHandsMeetInFrontOfTheChest() throws {
    let rows = try Self.table(), builds = try Self.builds()
    for build in builds {
      let right = Self.pose(build, rows[0], side: 1, excite: 1, beat: 1), left = Self.pose(build, rows[1], side: -1, excite: 1, beat: 1)
      let apart = Self.pose(build, rows[0], side: 1, excite: 1, beat: -1)
      // Together on the beat, in front of the chest at about its height, the fingers barely past each other.
      #expect(simd_length(right.hand - left.hand) < 0.12 && right.tip.x > -0.07)
      #expect(right.hand.z < -0.2 && abs(right.hand.y - build.shoulder[1]) < 0.25)
      #expect(apart.hand.x > right.hand.x + 0.02, "the hands part between claps")
    }
  }
}
