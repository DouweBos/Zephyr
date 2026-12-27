import Foundation
import Testing
@testable import ZephyrKit

/// Pace partners mid-ride: changing partner, the catch-up when you're dropped, and their kit.
struct PacePartnerChangeTests {
  init() { TestCatalog.load() }

  @Test func aDroppedRidersPartnerEasesUntilTheyreBackButTheirPowerIsTheirOwn() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    let partner = PacePartner(name: "Ansel Hart", wattsPerKg: 2.4, pace: .endurance)
    var rig = GroupRideVarietyTests.Rig(route: route, partner: partner)
    rig.ride(seconds: 30) { _ in 2.4 * 72 }
    // Sitting up: dropped past 5 s, the partner eases to 85% of their W/kg.
    rig.ride(seconds: 90) { _ in 90 }
    let dropped = try #require(rig.group.partnerStatus)
    #expect(dropped.gapSeconds > GroupRide.catchUpGapS && dropped.isWaiting && rig.group.partnerWaits)
    var held: [Double] = []
    rig.ride(seconds: 20, each: { held.append($0.pacePartner?.power ?? 0) }) { _ in 90 }
    let mean = held.reduce(0, +) / Double(held.count)
    #expect(abs(mean - 2.4 * 72 * GroupRide.catchUpShare) < 12)
    // Riding their own pace closes it, and they're back to their W/kg once you're in their group.
    var powers: [Double] = []
    var back = false
    rig.ride(seconds: 400, each: { group in
      powers.append(group.you.power)
      back = back || group.partnerStatus?.isWith == true
    }) { _ in 2.4 * 72 }
    #expect(back)
    #expect(!rig.group.partnerWaits)
    // Honest: the ride never adds a watt to yours.
    #expect(powers.allSatisfy { abs($0 - 2.4 * 72) < 0.001 })
  }

  @Test func changingPartnerPutsTheNewOneOnTheWheelAheadAndTheGroupBehindThem() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = GroupRideVarietyTests.Rig(route: route, partner: PacePartner(name: "Ansel Hart", wattsPerKg: 2.4, pace: .endurance))
    rig.ride(seconds: 60) { _ in 170 }
    let tempo = PacePartner.partners(ftp: 260, kg: 72).first { $0.pace == .tempo }!
    let count = rig.group.riders.count
    rig.group.changePartner(to: tempo)
    let now = try #require(rig.group.pacePartner)
    #expect(rig.group.riders.count == count)
    #expect(now.name == tempo.name && now.holdWattsPerKg == tempo.wattsPerKg && now.partnerPace == .tempo)
    #expect(now.distance > rig.distance && now.distance - rig.distance < 5)
    rig.ride(seconds: 120) { _ in tempo.wattsPerKg * 72 }
    #expect(rig.group.partnerStatus?.isWith == true)

    // From the group alone: a partner joins the ride and the group drops in behind them.
    var alone = GroupRideVarietyTests.Rig(route: route)
    alone.ride(seconds: 60) { _ in 170 }
    alone.group.changePartner(to: tempo)
    let joined = try #require(alone.group.pacePartner)
    #expect(joined.id == alone.group.riders.firstIndex { $0.id == joined.id })
    #expect(alone.group.bots.filter { $0.role == .group && $0.isOnRoad }.allSatisfy { $0.rank < 0 && ![-1, -2].contains($0.rank) })
    #expect(alone.group.bots.count <= GroupRide.maxBots)
  }

  @Test func partnersWearTheirPacesColourOnAWhiteBike() {
    let looks = PacePartner.Pace.allCases.map(RiderLook.pacePartner)
    #expect(Set(looks.map(\.jersey)).count == PacePartner.Pace.allCases.count)
    #expect(looks.allSatisfy { $0.design == .yoke && $0.frame == .white && $0.fade == $0.jersey && $0.helmet == $0.jersey })
  }
}
