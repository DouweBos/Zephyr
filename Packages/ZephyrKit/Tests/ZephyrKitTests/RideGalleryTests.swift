import Foundation
import Testing
@testable import ZephyrKit

/// The ride gallery's moments: milestones and the rider's own shots while there's room, a few scenic stills spread out,
/// at most eight a ride, and small thumbnails for the phone.
struct RideGalleryTests {
  private func moment(_ kind: RideMoment.Kind, _ caption: String, at second: Int, km: Double = 0) -> RideMoment {
    RideMoment(kind: kind, caption: caption, second: second, distance: km * 1000)
  }

  @Test func scenicStillsAreFewAndSpreadOut() {
    var planner = RideGalleryPlanner()
    #expect(planner.consider(moment(.scenic, "Seven Mills", at: 100, km: 1)) == .take)
    #expect(planner.consider(moment(.scenic, "Lighthouse", at: 130, km: 4)) == .skip, "too soon after the last still")
    #expect(planner.consider(moment(.scenic, "Lighthouse", at: 200, km: 2.5)) == .skip, "too close to the last scenic one")
    #expect(planner.consider(moment(.scenic, "Lighthouse", at: 200, km: 4)) == .take)
    #expect(planner.consider(moment(.scenic, "Belfry", at: 400, km: 8)) == .take)
    #expect(planner.consider(moment(.scenic, "Fort", at: 800, km: 14)) == .skip, "three a ride")
  }

  @Test func milestonesAreTakenOnceAndNeverTwiceInAMinute() {
    var planner = RideGalleryPlanner()
    #expect(planner.consider(moment(.summit, "Beacon Hill", at: 600)) == .take)
    #expect(planner.consider(moment(.summit, "Beacon Hill", at: 630)) == .skip)
    #expect(planner.consider(moment(.sprint, "Havenmouth Sprint", at: 631)) == .take, "another moment straight after")
    #expect(planner.consider(moment(.summit, "Beacon Hill", at: 1800)) == .take, "the next lap's")
  }

  @Test func aFullGalleryGivesUpScenesForMilestonesAndShots() {
    var planner = RideGalleryPlanner()
    planner.consider(moment(.scenic, "Seven Mills", at: 10, km: 1))
    planner.consider(moment(.manual, "Your shot", at: 20))
    for k in 0..<6 { planner.consider(moment(.summit, "Climb \(k)", at: 100 + k * 100)) }
    #expect(planner.taken.count == RideGalleryPlanner.maxStills)
    // A milestone gives way to nothing but takes the scene's place, then the oldest shot's.
    #expect(planner.consider(moment(.finish, "Harbour Crit", at: 2000)) == .replace(0))
    #expect(!planner.taken.contains { $0.kind == .scenic })
    #expect(planner.consider(moment(.levelUp, "Level 12", at: 2001)) == .replace(0))
    #expect(planner.consider(moment(.badge, "Mill Run", at: 2002)) == .skip, "only milestones left")
    #expect(planner.consider(moment(.manual, "Your shot", at: 2003)) == .skip)
    #expect(planner.taken.count == RideGalleryPlanner.maxStills)
  }

  @Test func shotsComeAtMostEveryTwoSeconds() {
    var planner = RideGalleryPlanner()
    #expect(planner.consider(moment(.manual, "Your shot", at: 10)) == .take)
    #expect(planner.consider(moment(.manual, "Your shot", at: 11)) == .skip)
    #expect(planner.consider(moment(.manual, "Your shot 2", at: 12)) == .take)
  }

  @Test func scenicLandmarksAreNearAndNotBehind() {
    let mill = Landmark(kind: .windmill, name: "Seven Mills", x: 80, y: 10, heading: 0)
    let behind = Landmark(kind: .lighthouse, name: "Lighthouse", x: -60, y: 0, heading: 0)
    let board = Landmark(kind: .segmentBoard, name: "Board", x: 5, y: 0, heading: 0)
    let far = Landmark(kind: .fort, name: "Fort", x: 400, y: 0, heading: 0)
    let marks = [mill, behind, board, far]
    #expect(RideGalleryPlanner.scenicLandmark(x: 0, y: 0, heading: 0, among: marks) == mill)
    #expect(RideGalleryPlanner.scenicLandmark(x: 0, y: 0, heading: .pi, among: marks) == behind, "riding the other way")
    #expect(RideGalleryPlanner.scenicLandmark(x: 200, y: 0, heading: 0, among: marks) == nil)
    #expect(!Landmark.aeolia.filter { RideGalleryPlanner.scenicKinds.contains($0.kind) }.isEmpty)
  }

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
