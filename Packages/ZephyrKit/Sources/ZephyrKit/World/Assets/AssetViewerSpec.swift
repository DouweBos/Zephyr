import Foundation

/// What Zephyr World's asset viewer (world/scenes/asset_viewer.tscn) is to show, written as the JSON it reads: model
/// files side by side, each by level, and how to light and frame them; with `shot`, the still to save.
nonisolated public struct AssetViewerSpec: Sendable, Equatable {
  public static let angles = ["front", "three-quarter", "side", "back", "top"]
  public static let times = ["morning", "midday", "evening", "night"]
  public static let weathers = ["clear", "overcast", "rain", "fog"]
  public static let levelViews = ["all", "near", "mid", "far"]

  public var assets: [WorldAsset]
  /// A variant per asset id, by name.
  public var variants: [String: String] = [:]
  public var angle = "three-quarter"
  public var yaw: Double?
  public var pitch: Double?
  public var time = "midday"
  public var weather = "clear"
  public var wireframe = false
  public var backdrop = "ground"
  public var levels = "all"
  public var turntable = false
  public var labels = true
  public var shot: String?

  public init(assets: [WorldAsset]) { self.assets = assets }

  public var json: Data {
    var root: [String: Any] = ["angle": angle, "time": time, "weather": weather, "wireframe": wireframe, "backdrop": backdrop,
                               "levels": levels, "turntable": turntable, "labels": labels]
    if let yaw { root["yaw"] = yaw }
    if let pitch { root["pitch"] = pitch }
    if let shot { root["shot"] = shot }
    root["items"] = assets.map { asset -> [String: Any] in
      var item: [String: Any] = ["id": asset.id, "label": asset.name, "category": asset.category.rawValue]
      if let name = variants[asset.id] {
        item["variant"] = name
        if let file = asset.variants.first(where: { $0.name == name })?.file { item["variant_file"] = file }
      }
      item["levels"] = asset.levels.map { level -> [String: Any] in
        var out: [String: Any] = ["name": level.name, "counts": "\(level.triangles) tris  \(level.vertices) verts"]
        if let file = level.file { out["file"] = file }
        return out
      }
      return item
    }
    return (try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .prettyPrinted])) ?? Data()
  }
}

/// Where the asset commands find things in a checkout.
nonisolated public enum AssetLocations {
  /// The models message `cargo run -p meshes --example models` writes, which Zephyr World's gallery renders the code models from.
  public static let modelsPath = "app/Zephyr/build/snapshots/models/models.zwl.gz"

  /// The checkout holding `start`, found upward by its `world/project.godot`.
  public static func repository(from start: URL) -> URL? {
    var folder = start.standardizedFileURL
    while true {
      if FileManager.default.fileExists(atPath: folder.appendingPathComponent("world/project.godot").path) { return folder }
      let parent = folder.deletingLastPathComponent()
      if parent.path == folder.path { return nil }
      folder = parent
    }
  }
}
