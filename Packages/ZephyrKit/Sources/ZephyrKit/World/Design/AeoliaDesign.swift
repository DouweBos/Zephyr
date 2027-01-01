import Foundation

/// Aeolia as authored in `Resources/Aeolia/aeolia.json` (spec/composites/aeolia-world-design.md): the coastline, regions
/// and the landforms the ground is shaped from, rivers and lakes, junctions, roads with their character and grade,
/// towns and landmarks. Positions in kilometres (x east, y north); heights, widths and radii in metres.
nonisolated struct AeoliaDesign: Decodable, Sendable {
  /// How the land meets the sea along a stretch of coast.
  enum CoastKind: String, Decodable, Sendable, CaseIterable {
    case beach, cliff, dyke, dune, flat
  }

  typealias Biome = ZephyrKit.Biome

  struct CoastPoint: Decodable, Sendable {
    let x: Double, y: Double, kind: CoastKind
    /// A cliff's height above the sea, metres.
    let height: Double

    init(from decoder: Decoder) throws {
      var c = try decoder.unkeyedContainer()
      x = try c.decode(Double.self)
      y = try c.decode(Double.self)
      kind = try c.decode(CoastKind.self)
      height = c.isAtEnd ? 0 : try c.decode(Double.self)
    }
  }

  struct Region: Decodable, Sendable {
    var name = ""
    let biome: Biome
    /// Ground level and how much it rolls above that, metres, over hills `scale` km across.
    let base: Double
    let relief: Double
    let scale: Double
    /// Share of the ground that's woodland, before clumping.
    let forest: Double
    var polygon: [[Double]] = []
    /// Its say where it overlaps others: land cover painted over a region outweighs it.
    var weight = 1.0
  }

  /// Land off the main coast, its own ring of coast points: offshore islets and stacks, or a causeway's strip of land. The
  /// land is the union of the coast and every islet, so an islet laid over the coast joins it.
  struct Islet: Decodable, Sendable {
    let name: String
    let coast: [CoastPoint]
  }

  /// A crest the ground rises to: heights along a line, falling away at `slope` metres per kilometre either side.
  struct Ridge: Decodable, Sendable {
    let name: String
    let slope: Double
    /// x, y, crest height.
    let line: [[Double]]
  }

  /// Ground eased to `level` inside `inner` km of a point, back to the land by `outer`.
  struct Flat: Decodable, Sendable {
    let name: String
    let x: Double, y: Double, inner: Double, outer: Double, level: Double
  }

  struct River: Decodable, Sendable {
    enum Kind: String, Decodable, Sendable { case river, canal }
    let name: String
    var kind: Kind = .river
    /// The valley floor's half-width and the sides out to the hills, metres; canals cut no valley.
    var valley: [Double] = []
    /// x, y, water level, width in metres (0 where it runs through a lake).
    let line: [[Double]]

    enum CodingKeys: String, CodingKey { case name, kind, valley, line }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      name = try c.decode(String.self, forKey: .name)
      kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .river
      valley = try c.decodeIfPresent([Double].self, forKey: .valley) ?? []
      line = try c.decode([[Double]].self, forKey: .line)
    }
  }

  struct Lake: Decodable, Sendable {
    let name: String
    let level: Double
    let polygon: [[Double]]
  }

  struct JunctionPlan: Decodable, Sendable {
    let id: String, name: String, x: Double, y: Double
    var elevation: Double?
  }

  /// A road as drawn: straight legs between its points, each corner an arc of its radius, as roads are designed.
  struct RoadPlan: Decodable, Sendable {
    enum Grade: String, Decodable, Sendable {
      /// Following the ground, smoothed and held under `maxGrade`.
      case follow
      /// An even grade between its ends and any pinned heights, as a pass road climbs.
      case steady
    }

    let name: String
    let from: String
    var to: String
    /// x, y, then optionally the corner's radius in metres (0 for the road's own) and a height to pin there.
    let path: [[Double]]
    var radius = 200.0
    /// Metres the road wanders either side between corners, as lanes do along field edges.
    var wiggle = 0.0
    var roadClass: RoadClass = .boulevard
    var grade: Grade = .follow
    var maxGrade = RoadBuilder.maxGrade
    /// Samples the ground is averaged over each way.
    var smoothing = RoadBuilder.smoothing
    /// Metres above the ground: dykes carry their roads high over the polders.
    var lift = 0.0
    /// How far either side the ground is shaped to the road, metres: narrow for a dyke, wide for a pass.
    var reach: Double?
    /// Shares of the road from `from`, surface, and a sector's name.
    var sectors: [[String]] = []
    /// Quiet roads get rough patches.
    var patched = false
    /// Instead of a drawn path, the road runs this far in from the coast, or this far beside a river (metres, right of
    /// the flow when positive).
    var follow: Follow?

    struct Follow: Decodable, Sendable {
      var coast: Double?
      var river: String?
      var offset: Double?
    }

    enum CodingKeys: String, CodingKey {
      case name, from, to, path, radius, wiggle, roadClass = "class", grade, maxGrade, smoothing, lift, reach, sectors, patched, follow
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      name = try c.decode(String.self, forKey: .name)
      from = try c.decode(String.self, forKey: .from)
      to = try c.decode(String.self, forKey: .to)
      path = try c.decodeIfPresent([[Double]].self, forKey: .path) ?? []
      radius = try c.decodeIfPresent(Double.self, forKey: .radius) ?? radius
      wiggle = try c.decodeIfPresent(Double.self, forKey: .wiggle) ?? 0
      roadClass = try c.decodeIfPresent(RoadClass.self, forKey: .roadClass) ?? .boulevard
      grade = try c.decodeIfPresent(Grade.self, forKey: .grade) ?? .follow
      maxGrade = try c.decodeIfPresent(Double.self, forKey: .maxGrade) ?? RoadBuilder.maxGrade
      smoothing = try c.decodeIfPresent(Int.self, forKey: .smoothing) ?? RoadBuilder.smoothing
      lift = try c.decodeIfPresent(Double.self, forKey: .lift) ?? 0
      reach = try c.decodeIfPresent(Double.self, forKey: .reach)
      patched = try c.decodeIfPresent(Bool.self, forKey: .patched) ?? false
      follow = try c.decodeIfPresent(Follow.self, forKey: .follow)
      // Sectors mix numbers and names: [from, to, surface, name?].
      var rows: [[String]] = []
      if var list = try? c.nestedUnkeyedContainer(forKey: .sectors) {
        while !list.isAtEnd {
          var row = try list.nestedUnkeyedContainer()
          var out = [String(try row.decode(Double.self)), String(try row.decode(Double.self)), try row.decode(String.self)]
          if !row.isAtEnd { out.append(try row.decode(String.self)) }
          rows.append(out)
        }
      }
      sectors = rows
    }
  }

  struct LandmarkPlan: Decodable, Sendable {
    let kind: String
    let name: String
    var point: [Double]?
    var moored: [Double]?
    var heading: Double?
    var road: String?
    var fraction: Double?
    var side: Double?
  }

  /// A climb island's bridge: which junction it leaves from, where the climb's foot lies (km) and which way it sets off
  /// (degrees counter-clockwise from east, away from the bridge).
  struct BridgePlan: Decodable, Sendable {
    let island: String
    let bridgehead: String
    let kind: BridgeKind
    let name: String
    let foot: [Double]
    let heading: Double
    var footElevation: Double?
  }

  let coast: [CoastPoint]
  let islets: [Islet]
  let `default`: Region
  let regions: [Region]
  let ridges: [Ridge]
  let flats: [Flat]
  let rivers: [River]
  let lakes: [Lake]
  /// Open ground in the woods, km: x, y, radius.
  let clearings: [[Double]]
  let junctions: [JunctionPlan]
  var roads: [RoadPlan]
  /// Junction, paving and metres along each road out of it.
  let centres: [[String]]
  /// Junction and town kind.
  let towns: [[String]]
  /// Streets terraced end to end beyond the town cores, like the Promenade's sea front.
  let streets: [Town.Street]
  let landmarks: [LandmarkPlan]
  let bridges: [BridgePlan]
  /// The classic climbs behind Summit Isle's gates, in the gates' order (the ride engine builds the gates).
  let hubClimbs: [String]

  enum CodingKeys: String, CodingKey {
    case coast, islets, `default`, regions, ridges, flats, rivers, lakes, clearings, junctions, roads, centres, towns, streets, landmarks,
         bridges, hub
  }

  struct Hub: Decodable { let climbs: [String] }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    coast = try c.decode([CoastPoint].self, forKey: .coast)
    islets = try c.decodeIfPresent([Islet].self, forKey: .islets) ?? []
    self.default = try c.decode(Region.self, forKey: .default)
    regions = try c.decode([Region].self, forKey: .regions)
    ridges = try c.decode([Ridge].self, forKey: .ridges)
    flats = try c.decode([Flat].self, forKey: .flats)
    rivers = try c.decode([River].self, forKey: .rivers)
    lakes = try c.decode([Lake].self, forKey: .lakes)
    clearings = try c.decode([[Double]].self, forKey: .clearings)
    junctions = try c.decode([JunctionPlan].self, forKey: .junctions)
    roads = try c.decode([RoadPlan].self, forKey: .roads)
    towns = try c.decode([[String]].self, forKey: .towns)
    streets = try c.decodeIfPresent([Town.Street].self, forKey: .streets) ?? []
    landmarks = try c.decode([LandmarkPlan].self, forKey: .landmarks)
    bridges = try c.decodeIfPresent([BridgePlan].self, forKey: .bridges) ?? []
    hubClimbs = try c.decodeIfPresent(Hub.self, forKey: .hub)?.climbs ?? []
    // Centres mix names and numbers: [junction, surface, metres].
    var rows: [[String]] = []
    var list = try c.nestedUnkeyedContainer(forKey: .centres)
    while !list.isAtEnd {
      var row = try list.nestedUnkeyedContainer()
      rows.append([try row.decode(String.self), try row.decode(String.self), String(try row.decode(Double.self))])
    }
    centres = rows
  }

  /// The island as shipped, or the file `ZEPHYR_AEOLIA_DESIGN` names (the island editor's renders); a broken file is a
  /// build error, so it fails loudly in tests.
  static let aeolia: AeoliaDesign = {
    guard let url = sourceURL, let data = try? Data(contentsOf: url) else {
      fatalError("aeolia.json is missing from ZephyrKit's resources")
    }
    do { return try JSONDecoder().decode(AeoliaDesign.self, from: data) } catch {
      fatalError("aeolia.json doesn't decode: \(error)")
    }
  }()

  /// Where `aeolia` is read from.
  static var sourceURL: URL? {
    ProcessInfo.processInfo.environment["ZEPHYR_AEOLIA_DESIGN"].map { URL(fileURLWithPath: $0) } ?? bundledURL
  }

  static var bundledURL: URL? { Bundle.module.url(forResource: "aeolia", withExtension: "json", subdirectory: "Aeolia") }
}

nonisolated extension AeoliaDesign.Region {
  enum CodingKeys: String, CodingKey { case name, biome, base, relief, scale, forest, polygon, weight }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    biome = try c.decode(AeoliaDesign.Biome.self, forKey: .biome)
    base = try c.decode(Double.self, forKey: .base)
    relief = try c.decode(Double.self, forKey: .relief)
    scale = try c.decode(Double.self, forKey: .scale)
    forest = try c.decode(Double.self, forKey: .forest)
    polygon = try c.decodeIfPresent([[Double]].self, forKey: .polygon) ?? []
    weight = try c.decodeIfPresent(Double.self, forKey: .weight) ?? 1
  }
}
