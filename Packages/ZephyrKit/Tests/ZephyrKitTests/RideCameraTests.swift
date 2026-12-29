import Foundation
import Testing
@testable import ZephyrKit

/// The ride's cameras: C steps through them in order, the number keys pick one, and the companion and shifters ask for
/// them over the same commands.
struct RideCameraTests {
  @Test func cStepsThroughEveryCameraAndBackToTheChase() {
    var camera = RideCamera.chase
    var seen: [RideCamera] = []
    for _ in RideCamera.allCases {
      seen.append(camera)
      camera = camera.next
    }
    #expect(seen == [.chase, .firstPerson, .roadside, .drone, .high, .side])
    #expect(camera == .chase)
  }

  @Test func numberKeysPickACamera() {
    #expect(RideCamera(key: "1") == .chase && RideCamera(key: "2") == .firstPerson && RideCamera(key: "3") == .roadside)
    #expect(RideCamera(key: "4") == .drone && RideCamera(key: "6") == .side)
    #expect(RideCamera(key: "0") == nil && RideCamera(key: "7") == nil && RideCamera(key: "c") == nil)
    #expect(RideCamera.allCases.allSatisfy { RideCamera(key: $0.key) == $0 })
  }

  @Test func rideScriptsNameTheCameras() {
    #expect(RideCamera(scriptName: "first") == .firstPerson && RideCamera(scriptName: "drone") == .drone)
    #expect(RideCamera(scriptName: "roadside") == .roadside && RideCamera(scriptName: "chase") == .chase)
    #expect(RideCamera(scriptName: "orbit") == nil)
  }

  @Test func cameraCommandsAndTheShownCameraCrossTheStream() throws {
    var status = RideRemoteStatus(title: "Beech Hills", phase: .riding)
    status.camera = .drone
    let messages: [RideRemoteMessage] = [.status(status), .command(.cycleCamera), .command(.camera(.firstPerson))]
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(messages.map(RideRemoteCodec.frame).reduce(Data(), +)) == messages)
    // A Mac from before cameras sends no camera; the phone reads past it.
    let old = try JSONEncoder().encode(RideRemoteStatus(title: "Beech Hills", phase: .riding))
    #expect(try JSONDecoder().decode(RideRemoteStatus.self, from: old).camera == nil)
  }
}
