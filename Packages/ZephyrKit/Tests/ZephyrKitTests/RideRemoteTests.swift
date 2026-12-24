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
}
