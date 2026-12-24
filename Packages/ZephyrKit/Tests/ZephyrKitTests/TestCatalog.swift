import Foundation
@testable import ZephyrKit

/// Loads the catalog the Worker serves, from the repository, so tests plan from the same workouts the app does.
enum TestCatalog {
  static let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../../../../worker/catalog/catalog.json").standardizedFileURL

  static func load() {
    guard !WorkoutLibrary.isLoaded else { return }
    WorkoutLibrary.load(try! WorkoutCatalog.decode(Data(contentsOf: url)))
  }
}
