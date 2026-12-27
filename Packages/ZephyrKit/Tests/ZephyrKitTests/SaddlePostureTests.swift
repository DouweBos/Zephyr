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

  /// Rides `seconds` at `power` on the flat, stepped at 30 fps; returns the highest standing and sprint seen.
  private func ride(_ posture: inout SaddlePosture, power: Double, seconds: Double, cadence: Double = 95) -> (Double, Double) {
    var most = (0.0, 0.0)
    for _ in 0..<Int(seconds * 30) {
      posture.update(grade: 0, cadence: cadence, power: power, ftp: 250, dt: 1.0 / 30)
      most = (max(most.0, posture.standing), max(most.1, posture.sprint))
    }
    return most
  }

  @Test func jumpsOutOfTheSaddleToSprint() {
    var posture = SaddlePosture()
    _ = ride(&posture, power: 200, seconds: 60)
    #expect(posture.standing == 0)
    _ = ride(&posture, power: 750, seconds: SaddlePosture.sprintRiseS + 0.05)
    #expect(posture.standing == 1)
    #expect(posture.sprint == 1)
  }

  @Test func staysSeatedThroughSteadyAndThresholdEfforts() {
    var posture = SaddlePosture()
    #expect(ride(&posture, power: 420, seconds: 120).0 == 0)
    var interval = SaddlePosture()
    _ = ride(&interval, power: 180, seconds: 60)
    // A jump to threshold, or a hard surge without the cadence to stand to.
    #expect(ride(&interval, power: 290, seconds: 60).0 == 0)
    var grinding = SaddlePosture()
    _ = ride(&grinding, power: 180, seconds: 60)
    #expect(ride(&grinding, power: 700, seconds: 5, cadence: 40).0 == 0)
  }

  @Test func sitsDownWhenTheSprintFades() {
    var posture = SaddlePosture()
    _ = ride(&posture, power: 200, seconds: 60)
    _ = ride(&posture, power: 800, seconds: 12)
    #expect(posture.standing == 1)
    _ = ride(&posture, power: 220, seconds: 1)
    #expect(posture.standing == 0)
    #expect(posture.sprint == 0)
  }

  @Test func aLongSurgeSettlesBackIntoTheSaddle() {
    var posture = SaddlePosture()
    _ = ride(&posture, power: 200, seconds: 60)
    _ = ride(&posture, power: 450, seconds: 60)
    #expect(posture.standing == 0)
  }
}
