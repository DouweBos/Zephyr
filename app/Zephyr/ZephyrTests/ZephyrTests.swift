import Testing
import ZephyrKit
@testable import Zephyr

struct ZephyrTests {
    @Test func libraryLoads() {
        #expect(!WorkoutLibrary.all.isEmpty)
    }
}
