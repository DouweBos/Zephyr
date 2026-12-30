import Foundation
import Testing
@testable import ZephyrKit

struct WeatherTests {
  init() { TestCatalog.load() }

  @Test func strengthSwapIsLoadEquivalent() throws {
    let pick = try #require(StrengthLibrary.closest(toTSS: 45, preferring: .foundation))
    #expect(abs(pick.estimatedTSS - 45) < 25)
  }
}
