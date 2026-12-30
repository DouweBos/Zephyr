import Foundation
@testable import ZephyrKit

/// Loads the catalog as the Worker serves it, every workout expanded, so tests read the same workouts the app does
/// (`npx tsx engine/scripts/write-served-catalog.ts` writes it; the engine's tests check it's current).
enum TestCatalog {
  static let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../Fixtures/served-catalog.deflate").standardizedFileURL

  static let catalog: WorkoutCatalog = {
    let data = try! (Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data
    return try! WorkoutCatalog.decode(data)
  }()

  static func load() {
    guard !WorkoutLibrary.isLoaded else { return }
    WorkoutLibrary.load(catalog)
  }
}
