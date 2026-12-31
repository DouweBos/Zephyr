import Foundation
import Testing
@testable import ZephyrKit

/// What progression still reads on the device: a test's FTP from its best powers (the server awards the rest).
struct ProgressionTests {
  init() { TestCatalog.load() }

  @Test func theTestFTPFromACurveMatchesTheStream() {
    let power = (0..<1500).map { $0 < 1200 ? 300.0 : 150 }
    #expect(FitnessTest.ftp20.ftp(from: power) == FitnessTest.ftp20.ftp(curve: PowerCurve.meanMax(power)))
    #expect(FitnessTest.ftp20.ftp(curve: [1200: 300]) == 279)
  }
}
