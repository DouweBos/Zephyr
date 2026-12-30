import Foundation

/// Where the world's design and the classic climbs' files are, for the ride engine to build the same world.
nonisolated public enum WorldResources {
  /// `aeolia.json`, or the file `ZEPHYR_AEOLIA_DESIGN` names.
  public static var designURL: URL? { AeoliaDesign.sourceURL }

  /// The folder of bundled climb files.
  public static var climbsDirectory: URL? { Bundle.module.url(forResource: "Climbs", withExtension: nil) }

  /// Aeolia's baked level: `ZEPHYR_AEOLIA_LEVEL`'s folder, else the repository's `world/level/aeolia` once
  /// `zephyr-island bake` has written it (not while `ZEPHYR_AEOLIA_DESIGN` names another design). Nil without one.
  public static var levelDirectory: URL? {
    let environment = ProcessInfo.processInfo.environment
    let folder: URL
    if let level = environment["ZEPHYR_AEOLIA_LEVEL"] {
      folder = URL(fileURLWithPath: level)
    } else if environment["ZEPHYR_AEOLIA_DESIGN"] == nil {
      // This file sits seven levels down from the repository's root.
      folder = (0..<7).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        .appendingPathComponent("world/level/aeolia")
    } else {
      return nil
    }
    return FileManager.default.fileExists(atPath: folder.appendingPathComponent("level.json").path) ? folder : nil
  }
}
