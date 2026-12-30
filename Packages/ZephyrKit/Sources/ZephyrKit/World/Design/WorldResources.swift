import Foundation

/// Where the world's design and the classic climbs' files are, for the ride engine to build the same world.
nonisolated public enum WorldResources {
  /// `aeolia.json`, or the file `ZEPHYR_AEOLIA_DESIGN` names.
  public static var designURL: URL? { AeoliaDesign.sourceURL }

  /// The folder of bundled climb files.
  public static var climbsDirectory: URL? { Bundle.module.url(forResource: "Climbs", withExtension: nil) }
}
