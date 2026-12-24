import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

struct ZephyrTests {
    @Test func libraryLoads() {
        #expect(!WorkoutLibrary.all.isEmpty)
    }

    @MainActor @Test func localStoreRoundTrips() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileLocalStore(directory: dir)
        #expect(store.load() == nil)
        store.save(LocalSnapshot(profile: AthleteProfile(), onboarded: true, plan: nil, activities: [], changes: [:]))
        #expect(FileLocalStore(directory: dir).load()?.onboarded == true)
    }

    @MainActor @Test func unreadableFileIsNeverOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileLocalStore(directory: dir)
        let file = dir.appendingPathComponent("zephyr.json")
        try Data("not json".utf8).write(to: file)
        #expect(store.load() == nil)
        store.save(.empty)
        #expect(try Data(contentsOf: file) == Data("not json".utf8))
    }
}
