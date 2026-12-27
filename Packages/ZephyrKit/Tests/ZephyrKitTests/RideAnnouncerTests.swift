import Foundation
import Testing
@testable import ZephyrKit

struct RideAnnouncerTests {
  private func route(with kind: Segment.Kind) throws -> (Route, RouteSegment) {
    let route = try #require(RouteLibrary.aeolia.first { $0.segments.contains { $0.segment.kind == kind } })
    return (route, try #require(route.segments.first { $0.segment.kind == kind }))
  }

  @Test func movesAreSaidOneAtATimeAndStaleOnesDropped() throws {
    let (route, _) = try route(with: .climb)
    var group = GroupRide(seed: 3, yourKg: 72, yourFTP: 250, at: 1000, isLoop: route.isLoop)
    let you = group.you.distance
    let bots = group.riders.indices.filter { group.riders[$0].role == .group && group.riders[$0].isOnRoad }
    var announcer = RideAnnouncer()
    announcer.observe(group: group, route: route, distance: you, time: 0)
    #expect(announcer.current == nil)
    // An attack beside you, and two riders off up the road in the same breath.
    group.riders[bots[0]].move = .attack(until: 60)
    group.riders[bots[1]].move = .breakaway(until: 400)
    group.riders[bots[2]].move = .breakaway(until: 400)
    announcer.observe(group: group, route: route, distance: you, time: 1)
    #expect(announcer.current?.kind == .attack)
    #expect(announcer.current?.message == "\(group.riders[bots[0]].name) attacks")
    // The break waits its turn rather than stacking on top.
    announcer.observe(group: group, route: route, distance: you, time: 3)
    #expect(announcer.current?.kind == .attack)
    announcer.observe(group: group, route: route, distance: you, time: 6)
    #expect(announcer.current?.kind == .breakaway)
    #expect(announcer.current?.message.contains(" and ") == true)
    // Up the road, then back to you: caught.
    group.riders[bots[1]].distance = you + 300
    group.riders[bots[2]].distance = you + 310
    announcer.observe(group: group, route: route, distance: you, time: 11)
    #expect(announcer.current == nil)
    group.riders[bots[1]].move = .spent(until: 500)
    group.riders[bots[2]].move = .spent(until: 500)
    group.riders[bots[1]].distance = you - 2
    group.riders[bots[2]].distance = you + 4
    announcer.observe(group: group, route: route, distance: you, time: 12)
    #expect(announcer.current?.kind == .caught)
    // A line that waited longer than 12 s is dropped, not said late.
    group.riders[bots[3]].move = .attack(until: 90)
    announcer.observe(group: group, route: route, distance: you, time: 13)
    announcer.observe(group: group, route: route, distance: you, time: 30)
    #expect(announcer.current == nil)
  }

  @Test func aKOMLineIsSaidOnceALapBeforeItAndTheSprintWhenItStarts() throws {
    let (hills, climb) = try route(with: .climb)
    let group = GroupRide(seed: 3, yourKg: 72, yourFTP: 250, at: climb.endM - 450, isLoop: hills.isLoop)
    var announcer = RideAnnouncer()
    announcer.observe(group: group, route: hills, distance: climb.endM - 450, time: 0)
    #expect(announcer.current?.kind == .kom)
    #expect(announcer.current?.message == "KOM line in 450 m: \(climb.segment.name)")
    announcer.observe(group: group, route: hills, distance: climb.endM - 200, time: 6)
    #expect(announcer.current == nil)

    let (flats, sprint) = try route(with: .sprint)
    var field = GroupRide(seed: 5, yourKg: 72, yourFTP: 250, at: sprint.endM - 260, isLoop: flats.isLoop)
    let k = try #require(field.riders.indices.first { field.riders[$0].role == .group && field.riders[$0].isOnRoad })
    var said = RideAnnouncer()
    said.observe(group: field, route: flats, distance: sprint.endM - 260, time: 0)
    field.riders[k].distance = sprint.endM - 240
    field.riders[k].move = .sprint(until: 14)
    said.observe(group: field, route: flats, distance: sprint.endM - 260, time: 1)
    #expect(said.current?.kind == .sprint)
    #expect(said.current?.message == "Sprint on: \(sprint.segment.name)")
  }
}
