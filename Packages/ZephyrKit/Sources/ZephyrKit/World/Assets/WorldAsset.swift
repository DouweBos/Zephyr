import Foundation

/// One of the smaller model files Zephyr World draws (spec/composites/island-editor.md, Assets): a bike part, rider,
/// spectator, animal, building, tree, rock or prop, with its levels of detail and variants. The app's code-built
/// models aren't listed: Zephyr World's gallery renders them from the models message by `<kind>-<variant>`.
nonisolated public struct WorldAsset: Sendable, Equatable, Identifiable {
  public enum Category: String, Sendable, CaseIterable, Codable {
    case bikes, riders, spectators, animals, buildings, trees, nature, props
  }

  /// One level of detail: near, mid or far.
  public struct Level: Sendable, Equatable, Codable {
    public var name: String
    /// The file it's drawn from.
    public var file: String?
    public var triangles: Int
    public var vertices: Int
    /// Its box, metres, y up.
    public var min: [Double]
    public var max: [Double]
    public var textures: [Texture] = []

    public struct Texture: Sendable, Equatable, Codable {
      public var name: String
      public var width: Int
      public var height: Int
    }

    public init(name: String, file: String? = nil, triangles: Int, vertices: Int, min: [Double], max: [Double], textures: [Texture] = []) {
      (self.name, self.file, self.triangles, self.vertices, self.min, self.max, self.textures) = (name, file, triangles, vertices, min, max, textures)
    }

    public var size: SIMD3<Double> {
      min.count == 3 && max.count == 3 ? SIMD3(max[0] - min[0], max[1] - min[1], max[2] - min[2]) : .zero
    }
  }

  /// `<category>/<file name>`.
  public let id: String
  public var name: String
  public var category: Category
  public var levels: [Level]
  /// Its other looks: a spectator's gestures, an animal's poses (files beside it), a rider's kits.
  public var variants: [Variant] = []
  public var animations: [String] = []
  /// The code model it's modelled to replace (`house-2`), from its sidecar.
  public var replaces: String?
  /// A boat sits in the water, not on the ground.
  public var afloat = false
  /// How far its foundations reach below ground by design (its sidecar's), metres.
  public var foundation = 0.0
  /// Its sidecar's pivot when its origin isn't its foot (`hub`, `free`): it stands where its placement puts it.
  public var pivot: String?

  public struct Variant: Sendable, Equatable, Codable {
    public var name: String
    public var file: String?
  }

  public var near: Level? { levels.first }
}

extension WorldAsset.Category {
  /// Where the generated model files (world/assets/generated/<folder>/) belong.
  public static func of(generated folder: String, file: String) -> Self? {
    switch folder {
    case "bike": .bikes
    case "rider": .riders
    case "trees": .trees
    case "life":
      file.hasPrefix("person") ? .spectators : ["cow", "sheep", "horse"].contains { file.hasPrefix($0) } ? .animals : .props
    default: nil
    }
  }
}
