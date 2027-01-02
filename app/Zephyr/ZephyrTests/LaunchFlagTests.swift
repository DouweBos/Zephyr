import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Launch flags land in the defaults as text (`-ZephyrTrainerDifficulty 1` is the string "1"), beside the values the
/// app itself stores as numbers and Bools; the trainer feel reads both.
struct LaunchFlagTests {
    private func defaults(_ values: [String: Any]) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "zephyr.tests.flags.\(UUID().uuidString)"))
        for (key, value) in values { defaults.set(value, forKey: key) }
        return defaults
    }

    @Test func theTrainerFeelReadsLaunchFlagsAsText() throws {
        typealias Key = ZephyrPreferences.Key
        let feel = ZephyrPreferences.trainerFeel(in: try defaults([
            Key.trainerDifficulty: "1", Key.descentFeel: "0.25", Key.steadyClimb: "YES", Key.virtualShifting: "YES",
            Key.roadFeel: "NO", Key.roadFeelStrength: " 1.5 ", Key.usesPowerMeter: "NO"
        ]))
        #expect(feel.difficulty == 1 && feel.descentShare == 0.25 && feel.roadFeelStrength == 1.5)
        #expect(feel.steadyClimb && feel.virtualShifting && !feel.roadFeel)
        #expect(!ZephyrPreferences.usesPowerMeter(in: try defaults([Key.usesPowerMeter: "NO"])))
    }

    @Test func storedValuesAndUnreadableTextKeepTheirMeaning() throws {
        typealias Key = ZephyrPreferences.Key
        let stored = try defaults([:])
        ZephyrPreferences.save(TrainerFeel(difficulty: 0.75, virtualShifting: true), in: stored)
        #expect(ZephyrPreferences.trainerFeel(in: stored) == TrainerFeel(difficulty: 0.75, virtualShifting: true))
        // Garbage falls back to the defaults, as an unset key does.
        let garbage = ZephyrPreferences.trainerFeel(in: try defaults([Key.trainerDifficulty: "hard", Key.roadFeel: "maybe"]))
        #expect(garbage.difficulty == TrainerFeel.defaultDifficulty && garbage.roadFeel)
        let flags = try defaults(["a": "true", "b": "0", "c": 1, "d": false])
        #expect(flags.flag(forKey: "a") == true && flags.flag(forKey: "b") == false)
        #expect(flags.flag(forKey: "c") == true && flags.flag(forKey: "d") == false && flags.flag(forKey: "e") == nil)
    }
}
