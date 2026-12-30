import Foundation
@testable import ZephyrKit

/// Moves a workout on as the engine would for the plain cases tests need: time and skips.
extension WorkoutPlayer {
  mutating func advance(by seconds: Int = 1) { self = previewing(at: position + seconds) }

  mutating func skipInterval() {
    guard let current else { return }
    self = previewing(at: current.endSec)
  }
}
