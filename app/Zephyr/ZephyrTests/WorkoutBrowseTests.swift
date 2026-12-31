import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The lobby's workouts by time and by type: tiles narrow the catalog, either or both, and count what each holds.
@MainActor
struct WorkoutBrowseTests {
    @Test func lengthsSplitAtThirtySixtyAndNinetyMinutes() {
        #expect(WorkoutLength(minutes: 29) == .under30)
        #expect(WorkoutLength(minutes: 30) == .to60)
        #expect(WorkoutLength(minutes: 89) == .to90)
        #expect(WorkoutLength(minutes: 90) == .over90)
    }

    @Test func everyCategoryHasOneType() {
        for category in WorkoutCategory.allCases {
            #expect(WorkoutType.allCases.filter { $0.categories.contains(category) }.count == 1)
        }
        #expect(WorkoutType(category: .sweetSpot) == .tempo)
        #expect(WorkoutType(category: .sprint) == .anaerobic)
        #expect(WorkoutType(category: .test) == .tests)
    }

    @Test func tilesNarrowTheCatalogEitherOrBothAndCountWhatTheyHold() throws {
        let all = WorkoutLibrary.families
        var browse = WorkoutBrowse()
        #expect(browse.workouts(in: all).count == all.count)
        browse.toggle(.threshold)
        let threshold = browse.workouts(in: all)
        #expect(!threshold.isEmpty && threshold.allSatisfy { $0.category == .threshold })
        browse.toggle(WorkoutLength.to60)
        let short = browse.workouts(in: all)
        #expect(short.allSatisfy { $0.category == .threshold && (30..<60).contains(WorkoutBrowse.minutes($0)) })
        #expect(browse.count(.to60, in: all) == short.count)
        #expect(WorkoutLength.allCases.map { browse.count($0, in: all) }.reduce(0, +) == threshold.count)
        // Shortest first, and today's workout is left out of the list it heads.
        #expect(short.map(WorkoutBrowse.minutes) == short.map(WorkoutBrowse.minutes).sorted())
        let first = try #require(short.first)
        #expect(!browse.workouts(in: all, excluding: first.id).contains { $0.id == first.id })
        browse.toggle(.threshold)
        #expect(browse.type == nil)
    }
}
