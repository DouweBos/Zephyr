import Foundation
import Testing
@testable import ZephyrKit

struct CorneringLeanTests {
  /// A circle of `radius` metres ridden anticlockwise (turning left).
  private func circle(radius: Double) -> Route {
    let samples = (0..<400).map { k -> RoadSample in
      let a = Double(k) / 400 * 2 * .pi
      return RoadSample(x: radius * cos(a), y: radius * sin(a), elevationM: 0)
    }
    return Route(id: "circle", name: "Circle", style: .flats, samples: samples, isLoop: true)
  }

  @Test func leansByTheAngleThatBalancesTheTurn() {
    // 10 m/s round a 40 m bend: atan(100 / (9.81 × 40)) ≈ 14.3°.
    let angle = CorneringLean.balance(speed: 10, curvature: 1.0 / 40) * 180 / .pi
    #expect(abs(angle - 14.3) < 0.1)
    #expect(CorneringLean.balance(speed: 10, curvature: -1.0 / 40) < 0)
    #expect(CorneringLean.balance(speed: 10, curvature: 0) == 0)
  }

  @Test func neverLeansPastTheTyresGrip() {
    #expect(CorneringLean.balance(speed: 20, curvature: 1.0 / 10) == CorneringLean.maxAngle)
    #expect(CorneringLean.balance(speed: 20, curvature: -1.0 / 10) == -CorneringLean.maxAngle)
  }

  @Test func rollsIntoTheBendSmoothly() {
    var lean = CorneringLean()
    let target = CorneringLean.balance(speed: 10, curvature: 1.0 / 40)
    lean.update(speed: 10, curvature: 1.0 / 40, dt: 1.0 / 60)
    #expect(lean.angle > 0 && lean.angle < target * 0.1)
    for _ in 0..<120 { lean.update(speed: 10, curvature: 1.0 / 40, dt: 1.0 / 60) }
    #expect(abs(lean.angle - target) < target * 0.01)
  }

  @Test func readsTheRoadsCurvature() {
    let route = circle(radius: 60)
    let curvature = route.curvature(at: 100)
    #expect(abs(curvature - 1.0 / 60) < 0.001)
    let straight = Route(id: "line", name: "Line", style: .flats,
                         samples: (0..<50).map { RoadSample(x: Double($0) * 10, y: 0, elevationM: 0) }, isLoop: false)
    #expect(abs(straight.curvature(at: 200)) < 1e-9)
  }
}
