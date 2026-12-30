import Foundation

/// Vets an asset before the world uses it (spec/composites/island-editor.md, Assets): its triangles and vertices per
/// level against its category's budget, texture sizes, missing levels of detail, its size in metres, and its pivot
/// standing on the ground at its middle.
nonisolated public enum AssetChecks {
  public struct Budget: Sendable, Equatable {
    /// Triangles and vertices for the near level; mid and far levels get a share of them.
    public var triangles: Int
    public var vertices: Int
    /// Largest texture side, pixels.
    public var texture: Int
    /// Height in metres it should stand within.
    public var height: ClosedRange<Double>
    /// Whether the world draws it far off, so it needs a lighter level.
    public var needsFar: Bool
    /// How far its base may sink below its pivot, metres: trees and rocks are planted into slopes.
    public var sink: Double = 0
  }

  /// Mid levels may carry this share of the near budget, far levels this.
  public static let midShare = 0.5
  public static let farShare = 0.15
  /// How far below or above the ground a pivot may sit: this share of the height, or 5 cm.
  public static let groundTolerance = 0.03
  /// How far off its middle a model may stand, as a share of its footprint.
  public static let centreTolerance = 0.25

  public static func budget(_ category: WorldAsset.Category) -> Budget {
    // The heaviest shipped model in each category with about a quarter's headroom (convention, unreviewed).
    switch category {
    case .bikes: Budget(triangles: 120_000, vertices: 60_000, texture: 2048, height: 0.01...1.3, needsFar: false)
    case .riders: Budget(triangles: 125_000, vertices: 65_000, texture: 4096, height: 1.0...2.1, needsFar: false)
    case .spectators: Budget(triangles: 8_000, vertices: 5_000, texture: 2048, height: 0.9...2.6, needsFar: true)
    case .animals: Budget(triangles: 2_000, vertices: 2_000, texture: 2048, height: 0.4...2.2, needsFar: false)
    case .buildings: Budget(triangles: 6_000, vertices: 12_000, texture: 2048, height: 2...60, needsFar: true, sink: 0.5)
    case .trees: Budget(triangles: 8_000, vertices: 11_000, texture: 2048, height: 0.3...40, needsFar: true, sink: 1.0)
    case .nature: Budget(triangles: 4_000, vertices: 8_000, texture: 2048, height: 0.05...40, needsFar: false, sink: 1.0)
    case .props: Budget(triangles: 4_000, vertices: 8_000, texture: 2048, height: 0.02...60, needsFar: false)
    }
  }

  public struct Finding: Sendable, Equatable, CustomStringConvertible {
    public let severity: IslandValidation.Severity
    public let code: String
    public let asset: String
    public let message: String
    public var description: String { "\(severity.rawValue) \(code) [\(asset)]: \(message)" }
  }

  public static func check(_ asset: WorldAsset) -> [Finding] {
    var out: [Finding] = []
    func add(_ severity: IslandValidation.Severity, _ code: String, _ message: String) {
      out.append(Finding(severity: severity, code: code, asset: asset.id, message: message))
    }
    let budget = budget(asset.category)
    for level in asset.levels {
      let share = level.name == "far" ? farShare : level.name == "mid" ? midShare : 1
      let tris = Int(Double(budget.triangles) * share), verts = Int(Double(budget.vertices) * share)
      if level.triangles > tris { add(.error, "over-triangles", "\(level.name): \(level.triangles) triangles, budget \(tris)") }
      if level.vertices > verts { add(.error, "over-vertices", "\(level.name): \(level.vertices) vertices, budget \(verts)") }
      for t in level.textures {
        if t.width == 0 { add(.warning, "texture-unreadable", "\(level.name): \(t.name)'s size couldn't be read") }
        if Swift.max(t.width, t.height) > budget.texture {
          add(.error, "texture-too-large", "\(level.name): \(t.name) is \(t.width)×\(t.height), budget \(budget.texture)")
        }
        if t.width > 0, t.width & (t.width - 1) != 0 || t.height & (t.height - 1) != 0 {
          add(.warning, "texture-not-power-of-two", "\(level.name): \(t.name) is \(t.width)×\(t.height)")
        }
      }
    }
    if budget.needsFar, !asset.levels.contains(where: { $0.name == "far" || $0.name == "mid" }) {
      add(.warning, "missing-lod", "\(asset.category.rawValue) are drawn far off: add a mid or far level")
    }
    if let near = asset.near { out += placement(asset, near, budget: budget) }
    return out
  }

  private static func placement(_ asset: WorldAsset, _ near: WorldAsset.Level, budget: Budget) -> [Finding] {
    var out: [Finding] = []
    func add(_ severity: IslandValidation.Severity, _ code: String, _ message: String) {
      out.append(Finding(severity: severity, code: code, asset: asset.id, message: message))
    }
    let size = near.size
    guard size.y > 0 else { return out }
    if !budget.height.contains(size.y) {
      let range = "\(format(budget.height.lowerBound))–\(format(budget.height.upperBound)) m"
      add(.error, "scale", "it stands \(format(size.y)) m tall; \(asset.category.rawValue) stand \(range) (modelled in metres?)")
    }
    // Riders and bike parts are posed in the bike's own space, and a model with its own pivot stands where it's placed.
    guard asset.category != .riders, asset.category != .bikes, asset.pivot == nil else { return out }
    let tolerance = Swift.max(0.05, size.y * groundTolerance)
    if !asset.afloat, near.min[1] > tolerance || near.min[1] < -(tolerance + Swift.max(budget.sink, asset.foundation)) {
      add(.error, "pivot-off-ground", "its base is \(format(near.min[1])) m from its pivot; models stand on y = 0")
    }
    let centre = SIMD2((near.min[0] + near.max[0]) / 2, (near.min[2] + near.max[2]) / 2)
    let footprint = Swift.max(size.x, size.z)
    if footprint > 0, (centre * centre).sum().squareRoot() > footprint * centreTolerance {
      add(.warning, "pivot-off-centre", "its middle is \(format(centre.x)), \(format(centre.y)) m from its pivot")
    }
    return out
  }

  /// Every asset's findings, with the files that couldn't be read.
  public static func check(_ catalog: AssetCatalog) -> [Finding] {
    catalog.unreadable.sorted { $0.key < $1.key }.map { Finding(severity: .error, code: "unreadable", asset: $0.key, message: $0.value) }
      + catalog.assets.flatMap { check($0) }
  }

  static func format(_ v: Double) -> String { String(format: abs(v) < 10 ? "%.2f" : "%.1f", v) }
}
