import Foundation

/// Every model file the asset commands list: the generated ones (world/assets/generated/) and modelled ones
/// (world/assets/models/<category>/<id>.glb, with `<id>_mid.glb` and
/// `<id>_far.glb` levels, `<id>_<variant>.glb` variants and an optional `<id>.json` sidecar).
nonisolated public struct AssetCatalog: Sendable {
  public private(set) var assets: [WorldAsset]
  /// Files that couldn't be read, with why.
  public private(set) var unreadable: [String: String] = [:]

  /// The sidecar beside a modelled file.
  public struct Sidecar: Codable, Sendable, Equatable {
    public var name: String?
    /// The code model it's modelled to replace, as `house-2`.
    public var replaces: String?
    public var afloat: Bool?
    /// How far its foundations reach below ground by design, metres: a plinth over a slope, a terrace walled down one.
    public var foundation: Double?
    /// Where its origin is when that isn't its foot: `hub` for sails turned about it, `free` for glyphs on a sign's face.
    public var pivot: String?
    /// Level files by name (`mid`, `far`), relative to the sidecar, when not named by the convention.
    public var levels: [String: String]?
    /// Variant files by name, relative to the sidecar.
    public var variants: [String: String]?
  }

  public static let levelSuffixes = ["mid", "far"]
  /// Riders take the app's kit colours (Theme.World.kits, in order).
  public static let animatedGestures = ["clap", "wave", "cheer", "flag"]
  public static let riderKits = ["salmon", "lilac", "mint", "sky", "sand", "navy"]

  public init(assets: [WorldAsset]) { self.assets = assets }

  public init(world: URL) {
    assets = []
    let generated = world.appendingPathComponent("assets/generated")
    for folder in Self.folders(generated) {
      scan(generated.appendingPathComponent(folder), category: { WorldAsset.Category.of(generated: folder, file: $0) })
    }
    let modelled = world.appendingPathComponent("assets/models")
    for folder in Self.folders(modelled) {
      guard let category = WorldAsset.Category(rawValue: folder) else { continue }
      scan(modelled.appendingPathComponent(folder), category: { _ in category })
    }
  }

  public func asset(_ id: String) -> WorldAsset? { assets.first { $0.id == id } }

  /// Assets matching `search` (in id or name) in `category`.
  public func filtered(category: WorldAsset.Category? = nil, search: String = "") -> [WorldAsset] {
    let needle = search.lowercased()
    return assets.filter { a in
      (category == nil || a.category == category) && (needle.isEmpty || a.id.lowercased().contains(needle) || a.name.lowercased().contains(needle))
    }
  }

  private static func folders(_ url: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter {
      var dir: ObjCBool = false
      return FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path, isDirectory: &dir) && dir.boolValue
    }.sorted()
  }

  // swiftlint:disable:next cyclomatic_complexity
  private mutating func scan(_ folder: URL, category: (String) -> WorldAsset.Category?) {
    let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".glb") }.sorted()
    let stems = Set(files.map { String($0.dropLast(4)) })
    // A file is a level or variant of another when that one's stem plus `_<word>` names it.
    func base(_ stem: String) -> (String, String)? {
      guard let cut = stem.lastIndex(of: "_") else { return nil }
      let head = String(stem[..<cut]), word = String(stem[stem.index(after: cut)...])
      return stems.contains(head) ? (head, word) : nil
    }
    for stem in stems.sorted() where base(stem) == nil {
      guard let category = category(stem) else { continue }
      let sidecar = (try? Data(contentsOf: folder.appendingPathComponent("\(stem).json")))
        .flatMap { try? JSONDecoder().decode(Sidecar.self, from: $0) }
      var levelFiles = [("near", "\(stem).glb")], variants: [WorldAsset.Variant] = []
      for other in stems.sorted() {
        guard let (head, word) = base(other), head == stem else { continue }
        if Self.levelSuffixes.contains(word) { levelFiles.append((word, "\(other).glb")) } else {
          variants.append(.init(name: word, file: folder.appendingPathComponent("\(other).glb").path))
        }
      }
      for (name, file) in (sidecar?.levels ?? [:]).sorted(by: { $0.key < $1.key }) where !levelFiles.contains(where: { $0.0 == name }) {
        levelFiles.append((name, file))
      }
      for (name, file) in (sidecar?.variants ?? [:]).sorted(by: { $0.key < $1.key }) {
        variants.append(.init(name: name, file: folder.appendingPathComponent(file).path))
      }
      var levels: [WorldAsset.Level] = [], animations: [String] = []
      for (name, file) in levelFiles {
        let url = folder.appendingPathComponent(file)
        do {
          let glb = try GLBModel(contentsOf: url)
          levels.append(WorldAsset.Level(name: name, file: url.path, triangles: glb.triangles, vertices: glb.vertices,
                                         min: glb.min.x.isFinite ? [glb.min.x, glb.min.y, glb.min.z] : [0, 0, 0],
                                         max: glb.max.x.isFinite ? [glb.max.x, glb.max.y, glb.max.z] : [0, 0, 0],
                                         textures: glb.textures.map { .init(name: $0.name, width: $0.width, height: $0.height) }))
          if name == "near" { animations = glb.animations }
        } catch {
          unreadable["\(category.rawValue)/\(stem)"] = "\(file): \(error.localizedDescription)"
        }
      }
      guard !levels.isEmpty else { continue }
      if category == .riders { variants += Self.riderKits.map { .init(name: "kit-\($0)") } }
      // Standing spectators clap, wave, cheer or hold a flag in the life shader; the other gestures are files of their own.
      if category == .spectators, stem.last?.isNumber == true { variants = Self.animatedGestures.map { .init(name: $0) } + variants }
      assets.append(WorldAsset(id: "\(category.rawValue)/\(stem)", name: sidecar?.name ?? stem, category: category,
                               levels: levels, variants: variants, animations: animations, replaces: sidecar?.replaces,
                               afloat: sidecar?.afloat ?? ["boat", "yacht"].contains { stem.contains($0) },
                               foundation: sidecar?.foundation ?? 0, pivot: sidecar?.pivot))
    }
  }
}
