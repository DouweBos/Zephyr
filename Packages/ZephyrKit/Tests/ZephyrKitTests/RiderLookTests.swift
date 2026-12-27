import Foundation
import Testing
@testable import ZephyrKit

struct RiderLookTests {
  @Test func theLookTravelsWithTheProfile() throws {
    var profile = AthleteProfile()
    #expect(profile.riderLook == .standard)
    profile.look = RiderLook(build: .woman, skin: .deep, hair: .blond, jersey: .red, accent: .black, design: .chevron,
                             sponsor: .klimmer, rims: .deep, tanWalls: true)
    let decoded = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(profile))
    #expect(decoded.look == profile.look)
    #expect(decoded.riderLook.build == .woman)
  }

  @Test func aProfileSavedBeforeTheGarageHasTheStandardLook() throws {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AthleteProfile())) as! [String: Any]
    json["look"] = nil
    let decoded = try JSONDecoder().decode(AthleteProfile.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(decoded.look == nil)
    #expect(decoded.riderLook == .standard)
  }

  @Test func rimDepthsAreThreeRealSizes() {
    #expect(RiderLook.Rims.allCases.map(\.millimetres) == [30, 50, 80])
  }
}
