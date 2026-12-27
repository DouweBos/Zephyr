import Foundation
import Testing
@testable import ZephyrKit

@MainActor
final class TestPage: RemotePage {
  let title = "Test"
  let columns = 2
  var playing = false
  var performed: [String] = []
  func buttons() -> [RemoteButton] { [RemoteButton("play", playing ? "Pause" : "Play"), .spacer] }
  func status() async -> String { "A very long first line that won't fit\nsecond|line\nthird" }
  func perform(_ id: String) async { performed.append(id); playing.toggle() }
}

@MainActor
struct DeviceTests {
  init() { TestCatalog.load() }

  @Test func framesSplitAtNineteenBytesAndReassemble() {
    let message = "G|0|Workout|3|skip|Skip|erg|Pause ERG|up|+5%"
    let frames = RemoteProtocol.frames(for: message)
    #expect(frames.allSatisfy { $0.count <= 20 })
    #expect(frames.dropLast().allSatisfy { $0[0] == 0 } && frames.last?[0] == 1)
    var reader = RemoteFrameReader()
    let out = frames.compactMap { reader.receive($0) }
    #expect(out == [message])
    #expect(RemoteProtocol.frames(for: "H") == [Data([1, 72])])
  }

  @Test func hubSendsLayoutsAndOnlyChanges() async {
    var sent: [String] = []
    let page = TestPage()
    let hub = RemoteHub(pages: [page]) { sent.append($0) }
    await hub.receive("H")
    #expect(sent == ["L|1", "G|0|Test|2|play|Play||", "S|0|A very long first lin...\nsecond/line"])
    sent.removeAll()
    await hub.tick()
    #expect(sent.isEmpty)
    await hub.receive("A|0|play")
    #expect(page.performed == ["play"])
    #expect(sent == ["G|0|Test|2|play|Pause||"])
    await hub.receive("V|7")
    #expect(hub.visible == 0)
  }

  @Test func parsesIndoorBikeData() {
    // Flags: speed present (bit0 = 0), cadence (bit2) and power (bit6): 0x0044.
    let data = Data([0x44, 0x00, 0xC4, 0x09, 0xB4, 0x00, 0xFA, 0x00])
    let parsed = FTMS.parseBikeData(data)
    #expect(parsed?.speedKph == 25)
    #expect(parsed?.cadence == 90)
    #expect(parsed?.power == 250)
    #expect(FTMS.parseHeartRate(Data([0x00, 142])) == 142)
    #expect(FTMS.parseHeartRate(Data([0x01, 0x2C, 0x01])) == 300)
    #expect(FTMS.Command.targetPower(250).data == Data([0x05, 0xFA, 0x00]))
    #expect(FTMS.parseResponse(Data([0x80, 0x05, 0x01]))! == (0x05, true))
  }

  @Test func playerStepsThroughIntervalsWithSkipPauseAndIntensity() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    var player = WorkoutPlayer(template: template, ftp: 300)
    #expect(player.current?.kind == .warmup)
    #expect(player.targetWatts == 135)
    player.skipInterval()
    #expect(player.current?.kind == .interval)
    #expect(player.targetWatts == 348)
    #expect(player.next?.kind == .recovery)
    player.adjustIntensity(by: 0.05)
    #expect(player.targetWatts == 365)
    player.toggleErg()
    #expect(player.ergWatts == nil)
    #expect(player.targetWatts == 365)
    player.toggleErg()
    player.advance(by: 60)
    #expect(player.timeLeftInInterval == 180)
    player.togglePause()
    player.advance(by: 60)
    #expect(player.timeLeftInInterval == 180)
    player.togglePause()
    while !player.isFinished { player.skipInterval() }
    #expect(player.currentIndex == nil)
  }

  @Test func recorderBuildsAScoredActivity() {
    var recorder = RideRecorder(startDate: .now)
    for _ in 0..<1800 { recorder.record(power: 250, heartRate: 150, cadence: 90) }
    let activity = recorder.activity(name: "Test", sessionID: "s", ftp: 250, profile: Fixtures.athlete)
    #expect(activity.sport == .virtualRide)
    #expect(abs((activity.tss ?? 0) - 50) < 0.5)
    #expect(activity.meanMax?[1200] == 250)
    #expect(activity.plannedSessionID == "s")
  }

  @Test func fixturesRainOnTheWeekend() {
    let forecast = Fixtures.forecast()
    #expect(forecast.count == 240)
    #expect(forecast.contains { $0.precipitationChance > 0.6 })
  }
}
