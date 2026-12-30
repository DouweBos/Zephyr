import Foundation
import Testing
@testable import ZephyrKit

/// The asset viewer's catalogue and checks (spec/composites/island-editor.md, Assets).
@Suite struct WorldAssetTests {
  /// A box `size` metres with its base `base` above the pivot, `triangles` triangles (as indices), and textures.
  static func glb(size: SIMD3<Double> = [1, 2, 1], base: Double = 0, offset: SIMD2<Double> = .zero, triangles: Int = 12,
                  textures: [(Int, Int)] = [], animations: [String] = [], translation: [Double]? = nil) -> Data {
    var bin = Data()
    var images: [[String: Any]] = [], views: [[String: Any]] = []
    for (w, h) in textures {
      var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
      for v in [w, h] { png.append(contentsOf: withUnsafeBytes(of: UInt32(v).bigEndian, Array.init)) }
      png.append(contentsOf: [8, 6, 0, 0, 0])
      views.append(["buffer": 0, "byteOffset": bin.count, "byteLength": png.count])
      images.append(["bufferView": views.count - 1, "mimeType": "image/png", "name": "tex\(images.count)"])
      bin.append(png)
      while bin.count % 4 != 0 { bin.append(0) }
    }
    let lo = [offset.x - size.x / 2, base, offset.y - size.z / 2], hi = [offset.x + size.x / 2, base + size.y, offset.y + size.z / 2]
    var node: [String: Any] = ["mesh": 0]
    if let translation { node["translation"] = translation }
    var json: [String: Any] = [
      "asset": ["version": "2.0"], "scenes": [["nodes": [0]]], "nodes": [node],
      "meshes": [["primitives": [["attributes": ["POSITION": 0], "indices": 1]]]],
      "accessors": [["count": 8, "type": "VEC3", "componentType": 5126, "min": lo, "max": hi],
                    ["count": triangles * 3, "type": "SCALAR", "componentType": 5125]],
      "materials": [["name": "paint"]],
      "animations": animations.map { ["name": $0, "channels": [], "samplers": []] },
    ]
    if !images.isEmpty { json["images"] = images; json["bufferViews"] = views; json["buffers"] = [["byteLength": bin.count]] }
    var text = try! JSONSerialization.data(withJSONObject: json)
    while text.count % 4 != 0 { text.append(0x20) }
    var out = Data("glTF".utf8)
    func u32(_ v: Int) { out.append(contentsOf: withUnsafeBytes(of: UInt32(v).littleEndian, Array.init)) }
    u32(2); u32(12 + 8 + text.count + (bin.isEmpty ? 0 : 8 + bin.count))
    u32(text.count); u32(0x4E4F_534A); out.append(text)
    if !bin.isEmpty { u32(bin.count); u32(0x004E_4942); out.append(bin) }
    return out
  }

  static func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("world-assets-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func aModelFileIsReadForCountsBoundsAndTextures() throws {
    let model = try GLBModel(data: Self.glb(size: [2, 3, 1], triangles: 40, textures: [(1024, 512)], animations: ["wave"],
                                            translation: [0, 1, 0]))
    #expect(model.triangles == 40 && model.vertices == 8)
    #expect(model.min.y == 1 && model.size == SIMD3(2, 3, 1))
    #expect(model.textures == [.init(name: "tex0", width: 1024, height: 512)])
    #expect(model.animations == ["wave"])
    #expect(throws: GLBModel.ReadError.self) { try GLBModel(data: Data("not a model".utf8)) }
  }

  @Test func filesGatherTheirLevelsVariantsAndSidecar() throws {
    let world = try Self.folder()
    let houses = world.appendingPathComponent("assets/models/buildings")
    try FileManager.default.createDirectory(at: houses, withIntermediateDirectories: true)
    try Self.glb(size: [6, 7, 8], triangles: 900).write(to: houses.appendingPathComponent("house_2.glb"))
    try Self.glb(size: [6, 7, 8], triangles: 60).write(to: houses.appendingPathComponent("house_2_far.glb"))
    try Self.glb(size: [6, 7, 8], triangles: 900).write(to: houses.appendingPathComponent("house_2_snowy.glb"))
    try Data(#"{"name": "Modelled house", "replaces": "house-2", "foundation": 1}"#.utf8).write(to: houses.appendingPathComponent("house_2.json"))
    let catalog = AssetCatalog(world: world)
    let file = try #require(catalog.asset("buildings/house_2"))
    #expect(file.name == "Modelled house" && file.replaces == "house-2" && file.foundation == 1)
    #expect(file.levels.map(\.name) == ["near", "far"])
    #expect(file.variants.map(\.name) == ["snowy"])
    #expect(catalog.filtered(category: .buildings, search: "modelled").map(\.id) == ["buildings/house_2"])
  }

  @Test func generatedFilesFallIntoTheirCategories() throws {
    let world = try Self.folder()
    let life = world.appendingPathComponent("assets/generated/life")
    try FileManager.default.createDirectory(at: life, withIntermediateDirectories: true)
    for name in ["person_0", "person_0_far", "person_0_crossed", "cow", "cow_lying", "fishing_boat"] {
      try Self.glb(size: [0.6, 1.7, 0.4]).write(to: life.appendingPathComponent("\(name).glb"))
    }
    let catalog = AssetCatalog(world: world)
    let person = try #require(catalog.asset("spectators/person_0"))
    #expect(person.levels.map(\.name) == ["near", "far"])
    #expect(person.variants.map(\.name) == AssetCatalog.animatedGestures + ["crossed"])
    #expect(catalog.asset("animals/cow")?.variants.map(\.name) == ["lying"])
    #expect(catalog.asset("props/fishing_boat")?.afloat == true)
  }

  private func asset(_ category: WorldAsset.Category, levels: [WorldAsset.Level]) -> WorldAsset {
    WorldAsset(id: "test", name: "test", category: category, levels: levels)
  }

  private func level(_ name: String = "near", tris: Int = 100, min: [Double] = [-0.5, 0, -0.5], max: [Double] = [0.5, 1.7, 0.5],
                     textures: [WorldAsset.Level.Texture] = []) -> WorldAsset.Level {
    WorldAsset.Level(name: name, triangles: tris, vertices: tris, min: min, max: max, textures: textures)
  }

  @Test func checksFlagBudgetsTexturesAndMissingLevels() {
    let budget = AssetChecks.budget(.spectators)
    let heavy = asset(.spectators, levels: [level(tris: budget.triangles + 1), level("far", tris: Int(Double(budget.triangles) * 0.2))])
    #expect(Set(AssetChecks.check(heavy).map(\.code)) == ["over-triangles", "over-vertices"])
    let textured = asset(.spectators, levels: [level(textures: [.init(name: "t", width: 8192, height: 8192), .init(name: "u", width: 1000, height: 512)]),
                                                level("far", tris: 10)])
    #expect(AssetChecks.check(textured).map(\.code) == ["texture-too-large", "texture-not-power-of-two"])
    #expect(AssetChecks.check(asset(.spectators, levels: [level()])).map(\.code) == ["missing-lod"])
    #expect(AssetChecks.check(asset(.animals, levels: [level()])).isEmpty)
  }

  @Test func checksFlagScaleAndPivot() {
    // Modelled in centimetres: 170 m tall.
    #expect(AssetChecks.check(asset(.animals, levels: [level(max: [50, 170, 50])])).map(\.code).contains("scale"))
    #expect(AssetChecks.check(asset(.animals, levels: [level(min: [-0.5, 0.4, -0.5], max: [0.5, 2.1, 0.5])])).map(\.code) == ["pivot-off-ground"])
    #expect(AssetChecks.check(asset(.animals, levels: [level(min: [1, 0, 1], max: [2, 1.7, 2])])).map(\.code) == ["pivot-off-centre"])
    // Trees may be planted up to a metre into the ground; a boat floats.
    #expect(AssetChecks.check(asset(.trees, levels: [level(min: [-1, -0.6, -1], max: [1, 9, 1]), level("mid")])).isEmpty)
    var boat = asset(.props, levels: [level(min: [-1, -0.8, -3], max: [1, 1.5, 3])])
    boat.afloat = true
    #expect(AssetChecks.check(boat).isEmpty)
    // A house's plinth reaches a metre down over a slope only when its sidecar says its foundations do.
    var house = asset(.buildings, levels: [level(min: [-4, -1, -5], max: [4, 9, 5]), level("far")])
    #expect(AssetChecks.check(house).map(\.code) == ["pivot-off-ground"])
    house.foundation = 1
    #expect(AssetChecks.check(house).isEmpty)
  }

  /// Decision 112's files as they ship: each names the code model it replaced, has its levels and passes its checks.
  @Test func theModelledFilesPassTheirChecks() throws {
    let world = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../world").standardizedFileURL
    let catalog = AssetCatalog(world: world)
    let modelled = catalog.assets.filter { $0.levels.first?.file?.contains("/assets/models/") == true }
    #expect(modelled.count >= 14)
    #expect(catalog.unreadable.filter { $0.key.hasPrefix("buildings/") || $0.key.hasPrefix("props/") }.isEmpty)
    for asset in modelled {
      #expect(asset.replaces?.contains("-") == true, "\(asset.id) names no code model")
      #expect(asset.levels.map(\.name).contains("mid"), "\(asset.id) has no mid level")
      #expect(AssetChecks.check(asset).filter { $0.severity == .error }.isEmpty, "\(asset.id): \(AssetChecks.check(asset))")
    }
  }

  @Test func theViewerSpecNamesEachLevelAndVariant() throws {
    let person = WorldAsset(id: "spectators/person_0", name: "person_0", category: .spectators,
                            levels: [level(), level("far")].map { var l = $0; l.file = "/w/\($0.name).glb"; return l },
                            variants: [.init(name: "film", file: "/w/person_0_film.glb")])
    var spec = AssetViewerSpec(assets: [person])
    spec.variants[person.id] = "film"
    spec.shot = "/tmp/x.png"
    let json = try #require(try JSONSerialization.jsonObject(with: spec.json) as? [String: Any])
    let item = try #require((json["items"] as? [[String: Any]])?.first)
    #expect(item["variant"] as? String == "film" && item["variant_file"] as? String == "/w/person_0_film.glb")
    #expect((item["levels"] as? [[String: Any]])?.compactMap { $0["file"] as? String } == ["/w/near.glb", "/w/far.glb"])
    #expect(json["shot"] as? String == "/tmp/x.png" && json["angle"] as? String == "three-quarter")
  }
}
