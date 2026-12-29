import Foundation
import Testing
@testable import ZephyrKit

struct RideRemoteTests {
  @Test func messagesSurviveTheStreamInAnyPieces() throws {
    let status = RideRemoteStatus(title: "Beech Hills", phase: .riding, power: 212, heartRate: 141, cadence: 88, speed: 31.2,
                                  distance: 4200, elapsedSec: 480, grade: 0.04,
                                  interval: .init(label: "Threshold", targetWatts: 250, secondsLeft: 95, next: "Recover"),
                                  junction: .init(name: "Beech Crossing", metres: 800, turn: .left), isErg: true)
    let messages: [RideRemoteMessage] = [.status(status), .command(.turn(.right)), .command(.harder), .idle]
    let stream = try messages.map(RideRemoteCodec.frame).reduce(Data(), +)
    // Split the stream into awkward chunks, as a network would.
    var deframer = RideRemoteCodec.Deframer()
    var received: [RideRemoteMessage] = []
    var offset = 0
    for size in [3, 1, 50, 7, 1000] where offset < stream.count {
      let end = min(stream.count, offset + size)
      received += try deframer.push(stream.subdata(in: offset..<end))
      offset = end
    }
    received += try deframer.push(stream.subdata(in: offset..<stream.count))
    #expect(received == messages)
  }

  @Test func aBrokenStreamIsRefused() {
    var deframer = RideRemoteCodec.Deframer()
    #expect(throws: (any Error).self) { try deframer.push(Data([0x7F, 0xFF, 0xFF, 0xFF, 1, 2])) }
  }

  @Test func segmentsAndTheNewActionsCrossTheStream() throws {
    var status = RideRemoteStatus(title: "Coast Road", phase: .riding, power: 380)
    status.segment = .init(name: "Havenmouth Sprint", kind: .sprint, elapsedSec: 12.4, metresToGo: 180, deltaToRecord: -1.2)
    status.segmentResult = .init(name: "Beacon Hill", kind: .climb, seconds: 312, previousBest: 320, rank: 2, fieldSize: 6)
    status.nextSegment = .init(name: "Chapel Wall", kind: .climb, metres: 2400)
    status.laps = 3
    status.inWorkout = false
    status.todaysWorkout = "Sweet Spot 3×12"
    let messages: [RideRemoteMessage] = [.status(status), .command(.lap), .command(.extendInterval), .command(.startTodaysWorkout),
                                         .command(.freeRide)]
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(messages.map(RideRemoteCodec.frame).reduce(Data(), +)) == messages)
    #expect(status.segmentResult?.isRecord == true)
    // A Mac on an older build sends none of it: the phone still reads its status.
    let old = Data(#"{"status":{"_0":{"title":"Old","phase":"riding","speed":0,"distance":0,"elapsedSec":0,"grade":0,"isErg":false}}}"#.utf8)
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: old) == .status(RideRemoteStatus(title: "Old", phase: .riding)))
  }

  @Test func theFinishedSummaryCrossesAndAnOlderPhoneReadsPastIt() throws {
    var status = RideRemoteStatus(title: "Polder Ring", phase: .finished, distance: 24_300, elapsedSec: 2_700)
    status.summary = .init(isSaved: true, durationSec: 2_700, distanceM: 24_300, climbedM: 40, tss: 38, normalizedPower: 182,
                           planLine: "Endurance 60 is done in your plan; the ride counts toward your fitness.")
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(RideRemoteCodec.frame(.status(status))) == [.status(status)])
    // A phone without the summary still reads the status: it's an added field, not a new version.
    let json = try JSONEncoder().encode(RideRemoteMessage.status(status))
    var object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
    var inner = try #require((object["status"] as? [String: Any])?["_0"] as? [String: Any])
    #expect(inner["summary"] != nil)
    inner["summary"] = nil
    object["status"] = ["_0": inner]
    var older = status
    older.summary = nil
    let stripped = try JSONSerialization.data(withJSONObject: object)
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: stripped) == .status(older))
  }

  @Test func theRaceCardAndResultCrossAndAnOlderPhoneReadsPastThem() throws {
    var status = RideRemoteStatus(title: "Harbour Crit City", phase: .riding, distance: 8_000, elapsedSec: 900)
    let position = RacePosition(place: 4, fieldSize: 31, gapToLeaderSeconds: 6, metresToGo: 12_000,
                                groups: [.init(label: .breakaway, riders: 2, gapSeconds: 6, hasYou: false),
                                         .init(label: .bunch, riders: 24, gapSeconds: 0, hasYou: true)],
                                droppedSeconds: nil, sprintPoints: 8, komPoints: 0, finished: false)
    let line = LineResult(key: "sprint-1", name: "Harbour sprint", kind: .sprint, lap: 1,
                          top: [.init(name: "You", points: 8, isYou: true)])
    let result = EventResult(eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 31, sprintPoints: 8)
    status.event = .init(name: "Harbour Crit City", kind: .race, distanceM: 20_000, position: position, line: line, finish: result)
    status.summary = .init(isSaved: true, durationSec: 1_800, distanceM: 20_000, eventResult: result)
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(RideRemoteCodec.frame(.status(status))) == [.status(status)])
    // A phone from before events reads past both fields: they're added, not a new version.
    let json = try JSONEncoder().encode(RideRemoteMessage.status(status))
    var object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
    var inner = try #require((object["status"] as? [String: Any])?["_0"] as? [String: Any])
    var summary = try #require(inner["summary"] as? [String: Any])
    inner["event"] = nil
    summary["eventResult"] = nil
    inner["summary"] = summary
    object["status"] = ["_0": inner]
    var older = status
    older.event = nil
    older.summary?.eventResult = nil
    let stripped = try JSONSerialization.data(withJSONObject: object)
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: stripped) == .status(older))
  }

  @Test func theGearAndDifficultyCrossAndOlderSidesReadPastThem() throws {
    var status = RideRemoteStatus(title: "Free ride", phase: .riding)
    status.gear = 15
    status.trainerDifficulty = 75
    var deframer = RideRemoteCodec.Deframer()
    let commands: [RideRemoteMessage] = [.command(.shift(up: true)), .command(.shift(up: false)), .command(.trainerDifficulty(25))]
    let frames = try ([.status(status)] + commands).map(RideRemoteCodec.frame).reduce(Data(), +)
    #expect(try deframer.push(frames) == [.status(status)] + commands)
    // An older phone, without the fields, reads the status as before.
    let json = try JSONEncoder().encode(RideRemoteMessage.status(status))
    var object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
    var inner = try #require((object["status"] as? [String: Any])?["_0"] as? [String: Any])
    #expect(inner["gear"] as? Int == 15 && inner["trainerDifficulty"] as? Int == 75)
    inner["gear"] = nil
    inner["trainerDifficulty"] = nil
    object["status"] = ["_0": inner]
    let older = RideRemoteStatus(title: "Free ride", phase: .riding)
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: JSONSerialization.data(withJSONObject: object)) == .status(older))
    // An older Mac doesn't know a command: the stream skips it and carries on.
    let unknown = Data(#"{"command":{"_0":{"warp":{}}}}"#.utf8)
    var length = UInt32(unknown.count).bigEndian
    let skipped = Data(bytes: &length, count: 4) + unknown + (try RideRemoteCodec.frame(.idle))
    #expect(try deframer.push(skipped) == [.idle])
  }

  @Test func theFenceBottleAndRivalsCrossAndOlderSidesReadPastThem() throws {
    var status = RideRemoteStatus(title: "Coastal Coffee Ride", phase: .riding)
    var event = RideRemoteStatus.EventStatus(name: "Coastal Coffee Ride", kind: .groupRide, distanceM: 30_000)
    event.fence = FenceStatus(aheadSeconds: 7, pastFenceM: 18, secondsLeft: 9)
    event.leftEvent = true
    event.catchUp = CatchUpStatus(metresToGroup: 64, readyInSeconds: 40, isTowing: false)
    event.rivalPicks = RivalPicks(yourWattsPerKg: 3.2, around: [.init(id: 3, name: "Ines Duarte", wattsPerKg: 3.2, category: .c, isRival: true)],
                                  easier: [], faster: [], rivals: [.init(id: 3, name: "Ines Duarte", wattsPerKg: 3.2, category: .c, isRival: true)])
    var position = RacePosition(place: 4, fieldSize: 20, gapToLeaderSeconds: 3, metresToGo: 5_000, groups: [], droppedSeconds: nil,
                                sprintPoints: 0, komPoints: 0, finished: false)
    position.ahead = .init(name: "Ines Duarte", gapSeconds: 1.2)
    position.behind = .init(name: "Kenji Morita", gapSeconds: -0.4)
    position.etaSeconds = 600
    position.rivals = [.init(id: 3, name: "Ines Duarte", place: 3, gapSeconds: 1.2)]
    event.position = position
    status.event = event
    status.rivals = [5_020]
    status.riders = [GroupStanding(id: 3, name: "Ines Duarte", wattsPerKg: 3.1, gapSeconds: 1.2, isYou: false, isRival: true)]
    var deframer = RideRemoteCodec.Deframer()
    let commands: [RideRemoteMessage] = [.command(.stickyBottle), .command(.rival(3))]
    let frames = try ([.status(status)] + commands).map(RideRemoteCodec.frame).reduce(Data(), +)
    #expect(try deframer.push(frames) == [.status(status)] + commands)
    // A phone or Mac from before them reads past the new fields, on the same protocol version.
    let json = try JSONEncoder().encode(RideRemoteMessage.status(status))
    var object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
    var inner = try #require((object["status"] as? [String: Any])?["_0"] as? [String: Any])
    var sent = try #require(inner["event"] as? [String: Any])
    var sentPosition = try #require(sent["position"] as? [String: Any])
    for key in ["fence", "leftEvent", "catchUp", "rivalPicks"] { sent[key] = nil }
    for key in ["ahead", "behind", "etaSeconds", "rivals"] { sentPosition[key] = nil }
    sent["position"] = sentPosition
    inner["event"] = sent
    inner["rivals"] = nil
    inner["riders"] = [["id": 3, "name": "Ines Duarte", "wattsPerKg": 3.1, "gapSeconds": 1.2, "isYou": false]]
    object["status"] = ["_0": inner]
    var older = status
    older.event = RideRemoteStatus.EventStatus(name: "Coastal Coffee Ride", kind: .groupRide, distanceM: 30_000,
                                               position: RacePosition(place: 4, fieldSize: 20, gapToLeaderSeconds: 3, metresToGo: 5_000,
                                                                      groups: [], droppedSeconds: nil, sprintPoints: 0, komPoints: 0,
                                                                      finished: false))
    older.rivals = nil
    older.riders = [GroupStanding(id: 3, name: "Ines Duarte", wattsPerKg: 3.1, gapSeconds: 1.2, isYou: false)]
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: JSONSerialization.data(withJSONObject: object)) == .status(older))
    #expect(RideRemoteCodec.version == 2)
  }

  @Test func theNextSegmentComesRoundALoop() throws {
    let route = try #require(RouteLibrary.aeolia.first { $0.isLoop && $0.segments.count >= 2 })
    let first = route.segments[0], last = try #require(route.segments.last)
    let before = try #require(route.segmentAhead(of: first.startM - 100))
    #expect(before.segment.id == first.id && abs(before.metres - 100) < 0.001)
    // Past the last one, the first comes round again on the next lap.
    let wrapped = try #require(route.segmentAhead(of: route.lengthM + last.startM + 1))
    #expect(wrapped.segment.id == first.id)
    #expect(abs(wrapped.metres - (route.lengthM - last.startM - 1 + first.startM)) < 0.001)
  }

  @Test func extendingAnIntervalHoldsItAMinuteLongerAndMovesTheRestBack() throws {
    TestCatalog.load()
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "vo2-5x4")), ftp: 300)
    player.skipInterval()
    let index = try #require(player.currentIndex), total = player.totalSec
    let left = player.timeLeftInInterval, nextStart = player.intervals[index + 1].startSec
    player.extendInterval()
    #expect(player.currentIndex == index)
    #expect(player.timeLeftInInterval == left + WorkoutPlayer.extendSeconds)
    #expect(player.intervals[index + 1].startSec == nextStart + WorkoutPlayer.extendSeconds)
    #expect(player.totalSec == total + WorkoutPlayer.extendSeconds)
  }
}

struct RideRemoteControllerTests {
  @Test func theFirstPhoneDrivesAndASecondOnlyWatches() throws {
    // Two phones signed in as the rider: the one connected first drives.
    let phones: [(id: String, order: Int, account: String?)] = [("b", 2, "sam"), ("a", 1, "sam")]
    #expect(RideRemoteAccess.controller(among: phones, rider: "sam") == "a")
    // When it goes, the next one in takes over; another rider's phone never drives.
    #expect(RideRemoteAccess.controller(among: [("b", 2, "sam"), ("c", 0, "alex")], rider: "sam") == "b")
    #expect(RideRemoteAccess.controller(among: [("c", 0, "alex")], rider: "sam") == nil)
    // The flag crosses on the status, and an older phone reads past it.
    var status = RideRemoteStatus(title: "Free ride", phase: .riding)
    status.viewOnly = true
    let data = try JSONEncoder().encode(RideRemoteMessage.status(status))
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: data) == .status(status))
    let json = try #require(String(data: data, encoding: .utf8))
    #expect(json.contains("viewOnly"))
  }
}
