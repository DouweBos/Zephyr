import Foundation
import Testing
@testable import ZephyrKit

/// The ride gallery's small thumbnails for the phone (which moments get a still is the ride engine's, in Rust).
struct RideGalleryTests {
  @Test func thumbnailsCrossToThePhoneWithinTheStreamsLimit() throws {
    let jpeg = Data(repeating: 0xAB, count: 4_000)
    let stills = RideMoment.Kind.allCases.map { RideRemoteStatus.Still(kind: $0, caption: "\($0)", jpeg: jpeg) } +
      [RideRemoteStatus.Still(kind: .manual, caption: "extra", jpeg: jpeg)]
    var summary = RideRemoteStatus.Summary(isSaved: true, durationSec: 3600, distanceM: 30_000)
    summary.gallery = RideRemoteStatus.Still.fitting(stills)
    #expect(summary.gallery?.count == stills.count, "eight 4 KB thumbnails fit")
    #expect(RideRemoteStatus.Still.fitting(stills, budget: 10_000).count == 2)
    var status = RideRemoteStatus(title: "Harbour Crit", phase: .finished)
    status.summary = summary
    let messages: [RideRemoteMessage] = [.status(status), .command(.snapPhoto)]
    let framed = try messages.map(RideRemoteCodec.frame)
    #expect(framed[0].count < RideRemoteCodec.maxMessageBytes)
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(framed.reduce(Data(), +)) == messages)
    // A Mac from before the gallery sends none.
    let old = try JSONEncoder().encode(RideRemoteStatus.Summary(isSaved: true))
    #expect(try JSONDecoder().decode(RideRemoteStatus.Summary.self, from: old).gallery == nil)
  }
}
