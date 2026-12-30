import Foundation
import Testing
@testable import ZephyrKit

struct RiderProfileTests {
  init() { TestCatalog.load() }

  let now = Date(timeIntervalSince1970: 1_767_000_000)
  var lastWeek: Date { now.addingTimeInterval(-7 * 86_400) }

  @Test func eachLimiterTrainsItsFocus() {
    #expect(PowerDimension.neuromuscular.focus == .anaerobic)
    #expect(PowerDimension.anaerobic.focus == .anaerobic)
    #expect(PowerDimension.map.focus == .vo2max)
    #expect(PowerDimension.ftp.focus == .threshold)
    #expect(TrainingBias.none.leaning(on: .vo2max).amount(.vo2max) == 1)
    var own = TrainingBias()
    own.setAmount(-1, for: .vo2max)
    #expect(own.leaning(on: .vo2max) == own, "the rider's own nudge on that focus wins")
    #expect(TrainingBias.none.leaning(on: .strength) == .none)
  }

  @Test func trainMyLimiterEndsWithItsBlockAndSaysSo() {
    var rider = Fixtures.athlete
    let blockEnd = now.addingTimeInterval(14 * 86_400)
    rider.trainsLimiter = true
    rider.limiterFocus = .vo2max
    rider.limiterUntil = blockEnd
    #expect(rider.limiter(on: now) == .vo2max)
    #expect(rider.limiter(on: blockEnd) == nil, "weeks from the next block plan without it")
    let early = rider.endLimiterIfBlockOver(today: now)
    #expect(!early)
    let ended = rider.endLimiterIfBlockOver(today: blockEnd)
    #expect(ended)
    #expect(rider.trainsLimiter == nil && rider.limiterFocus == nil && rider.limiterEnded == true)
    rider.limiterUntil = nil
    rider.trainsLimiter = true
    rider.limiterFocus = .vo2max
    #expect(rider.limiter(on: blockEnd.addingTimeInterval(365 * 86_400)) == .vo2max, "no block end set keeps it on")
  }
}
