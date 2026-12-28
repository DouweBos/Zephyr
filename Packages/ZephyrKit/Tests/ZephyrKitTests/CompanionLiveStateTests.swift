import Foundation
import Testing
@testable import ZephyrKit

struct CompanionLiveStateTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func riding(elapsed: Int = 600, left: Int = 90, label: String = "Over 105%", index: Int = 3, watts: Int = 273,
                      power: Int = 268) -> RideRemoteStatus {
    RideRemoteStatus(title: "Over-unders", phase: .riding, power: power, distance: 9_400, elapsedSec: elapsed,
                     interval: .init(label: label, targetWatts: watts, secondsLeft: left, next: "Under 90%", zone: 4, index: index),
                     isErg: true)
  }

  @Test func theClocksAreDatesSoTheyCountOnTheirOwn() throws {
    let state = CompanionLiveState(status: riding(), now: now)
    #expect(state.started == now.addingTimeInterval(-600))
    #expect(state.interval?.ends == now.addingTimeInterval(90) && state.interval?.zone == 4 && state.interval?.isErg == true)
    // Paused, the clocks stop: the seconds hold instead.
    var paused = riding()
    paused.phase = .paused
    let held = CompanionLiveState(status: paused, now: now)
    #expect(held.started == nil && held.interval?.ends == nil && held.interval?.secondsLeft == 90 && held.elapsedSec == 600)
    // Finished, the summary's numbers stand and there's no interval.
    var finished = riding()
    finished.phase = .finished
    finished.summary = .init(isSaved: true, durationSec: 640, distanceM: 9_500, normalizedPower: 231.6)
    let done = CompanionLiveState(status: finished, now: now)
    #expect(done.interval == nil && done.elapsedSec == 640 && done.distanceM == 9_500 && done.started == nil)
    #expect(done.power == 232)
  }

  @Test func itUpdatesAtOnceForANewIntervalAndOtherwiseEveryTwoSeconds() {
    let sent = CompanionLiveState(status: riding(), now: now)
    // A second on, the Mac's clock agrees: nothing new yet but the power, which waits.
    let later = now.addingTimeInterval(1)
    let same = CompanionLiveState(status: riding(elapsed: 601, left: 89, power: 280), now: later)
    #expect(!same.isWorthShowing(over: sent, sentAt: now, now: later))
    #expect(same.isWorthShowing(over: sent, sentAt: now, now: now.addingTimeInterval(2)))
    // A new interval or a clock thrown off (skipped, extended) goes at once.
    let next = CompanionLiveState(status: riding(elapsed: 601, left: 120, label: "Under 90%", index: 4, watts: 234), now: later)
    #expect(next.isWorthShowing(over: sent, sentAt: now, now: later))
    let extended = CompanionLiveState(status: riding(elapsed: 601, left: 149), now: later)
    #expect(extended.isWorthShowing(over: sent, sentAt: now, now: later))
    // A workout started from the Mac renames the ride.
    var renamed = riding(elapsed: 601, left: 89)
    renamed.title = "VO2max 5×4"
    #expect(CompanionLiveState(status: renamed, now: later).isWorthShowing(over: sent, sentAt: now, now: later))
    // Kept clocks don't jitter by the Mac's rounding.
    let kept = same.keepingClocks(of: sent)
    #expect(kept.started == sent.started && kept.interval?.ends == sent.interval?.ends)
    #expect(extended.keepingClocks(of: sent).interval?.ends == extended.interval?.ends)
    #expect(same.isWorthShowing(over: nil, sentAt: now, now: later))
  }
}
