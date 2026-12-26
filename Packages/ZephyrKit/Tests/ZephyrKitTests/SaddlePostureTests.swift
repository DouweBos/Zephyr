import Testing
@testable import ZephyrKit

struct SaddlePostureTests {
  /// Share of `seconds` spent standing at a grade and cadence, stepped at 30 fps.
  private func shareStanding(grade: Double, cadence: Double = 80, seconds: Double = 240, seed: Double = 0) -> Double {
    var posture = SaddlePosture(seed: seed)
    var standing = 0.0
    let dt = 1.0 / 30
    for _ in 0..<Int(seconds / dt) {
      posture.update(grade: grade, cadence: cadence, dt: dt)
      standing += posture.standing * dt
    }
    return standing / seconds
  }

  @Test func staysSeatedOnTheFlatAndGentleRises() {
    #expect(shareStanding(grade: 0) == 0)
    #expect(shareStanding(grade: 0.04) == 0)
  }

  @Test func standsMoreTheSteeperTheClimb() {
    let gentle = shareStanding(grade: 0.07), steep = shareStanding(grade: 0.12)
    #expect(gentle > 0.1 && gentle < 0.3)
    #expect(steep > gentle && steep < 0.95)
  }

  @Test func sitsWhileCoasting() {
    #expect(shareStanding(grade: 0.1, cadence: 0) == 0)
  }

  @Test func risesAndSitsSmoothly() {
    var posture = SaddlePosture()
    var last = 0.0
    for _ in 0..<(30 * 120) {
      posture.update(grade: 0.1, cadence: 80, dt: 1.0 / 30)
      #expect(abs(posture.standing - last) <= 1.0 / 30 / SaddlePosture.riseS + 1e-9)
      last = posture.standing
    }
  }

  @Test func seedsSpreadTheBouts() {
    var a = SaddlePosture(seed: 0), b = SaddlePosture(seed: 11)
    var differ = false
    for _ in 0..<(30 * 60) {
      a.update(grade: 0.1, cadence: 80, dt: 1.0 / 30)
      b.update(grade: 0.1, cadence: 80, dt: 1.0 / 30)
      if abs(a.standing - b.standing) > 0.5 { differ = true }
    }
    #expect(differ)
  }
}
