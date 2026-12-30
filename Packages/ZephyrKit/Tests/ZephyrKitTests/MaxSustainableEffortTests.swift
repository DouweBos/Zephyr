import Foundation
import Testing
@testable import ZephyrKit

struct MaxSustainableEffortTests {
  init() { TestCatalog.load() }

  @Test func chosenVO2RepsRideByFeelWithTheTrainerReleased() throws {
    let long = try #require(WorkoutLibrary.all.first { $0.id == "vo2-5x4" })
    let short = try #require(WorkoutLibrary.all.first { $0.id == "vo2-3015-3x13" })
    var profile = AthleteProfile()
    #expect(profile.asRidden(long) == long)

    profile.setMaxSustainableEffort(true, for: long.family)
    profile.setMaxSustainableEffort(true, for: short.family)
    for template in [long, short] {
      let ridden = profile.asRidden(template)
      let reps = ridden.steps(for: .indoor).filter(\.maxSustainable)
      #expect(!reps.isEmpty)
      #expect(reps.allSatisfy { $0.releasesTrainer && $0.target >= 1.05 })
      #expect(ridden.steps(for: .indoor).filter { !$0.maxSustainable }.allSatisfy { $0.target < 1.05 || $0.isRamp })
      // The % stays as the guide, so load and the plan are unchanged.
      #expect(ridden.intensityFactor() == template.intensityFactor())

      var player = WorkoutPlayer(template: ridden, ftp: 250)
      while player.current?.maxSustainable != true { player.skipInterval() }
      #expect(player.targetWatts == nil && player.ergWatts == nil)
      #expect(player.guideWatts != nil && player.ergStatus == .maxSustainable)
    }

    profile.setMaxSustainableEffort(false, for: long.family)
    #expect(profile.asRidden(long) == long)
    #expect(profile.maxSustainableFamilies == [short.family])
  }

  @Test func onlyVO2SessionsOfferIt() throws {
    let threshold = try #require(WorkoutLibrary.templates(in: .threshold).first)
    let test = try #require(WorkoutLibrary.all.first { $0.test != nil })
    #expect(!threshold.offersMaxSustainableEffort && !test.offersMaxSustainableEffort)
    let vo2 = WorkoutLibrary.templates(in: .vo2max)
    // Short reps (30/15, 30/30, 40/20) and long reps (2 to 6 minutes) offer it; 10 s bursts stay on ERG.
    let reps = vo2.filter {
      $0.id.hasPrefix("vo2-30") || $0.id.hasPrefix("vo2-40") || $0.id.range(of: #"^vo2-\d+x\d+$"#, options: .regularExpression) != nil
    }
    #expect(reps.count >= 10)
    #expect(reps.allSatisfy { $0.offersMaxSustainableEffort })
    #expect(!vo2.filter { $0.id.hasPrefix("vo2-1050") }.contains { $0.offersMaxSustainableEffort })
  }
}
