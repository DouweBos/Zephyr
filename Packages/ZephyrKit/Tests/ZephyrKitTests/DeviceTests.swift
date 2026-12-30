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

  @Test func fixturesRainOnTheWeekend() {
    let forecast = Fixtures.forecast()
    #expect(forecast.count == 240)
    #expect(forecast.contains { $0.precipitationChance > 0.6 })
  }
}
