import Foundation
import Testing
@testable import ZephyrKit

struct IntervalCueTests {
  private func riding(elapsed: Int = 600, left: Int = 90, label: String = "Over 105%", index: Int = 3, watts: Int = 273,
                      power: Int = 268) -> RideRemoteStatus {
    RideRemoteStatus(title: "Over-unders", phase: .riding, power: power, distance: 9_400, elapsedSec: elapsed,
                     interval: .init(label: label, targetWatts: watts, secondsLeft: left, next: "Under 90%", zone: 4, index: index),
                     isErg: true)
  }

  @Test func aNewIntervalIsFeltHarderOrEasierButALongerOneIsNot() {
    let over = riding(), under = riding(left: 120, label: "Under 90%", index: 4, watts: 234)
    #expect(IntervalCue(from: over, to: under) == .easier)
    #expect(IntervalCue(from: under, to: riding(left: 60, index: 5)) == .harder)
    // A minute more or a 5% nudge is the same interval.
    #expect(IntervalCue(from: over, to: riding(left: 150)) == nil)
    #expect(IntervalCue(from: over, to: riding(watts: 287)) == nil)
    // Nothing on the first status or out of a pause.
    var paused = over
    paused.phase = .paused
    #expect(IntervalCue(from: nil, to: under) == nil && IntervalCue(from: paused, to: under) == nil)
    // From a Mac that doesn't send the place, the name tells.
    var old = over, oldNext = under
    old.interval?.index = nil
    oldNext.interval?.index = nil
    #expect(IntervalCue(from: old, to: oldNext) == .easier)
  }
}
