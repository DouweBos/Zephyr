import Foundation

/// One change to Aeolia's design (spec/composites/island-editor.md): the island editor's window, CLI and MCP tools all
/// make these, so each is scriptable, undoable and tested. Positions in kilometres (x east, y north), heights,
/// widths and radii in metres, as in `aeolia.json`.
nonisolated public enum IslandEdit: Sendable, Equatable {
  /// Which landmark or region: its index in the design, or its name where that's unique.
  public enum Pick: Sendable, Equatable {
    case index(Int)
    case name(String)
  }

  /// Where a landmark stands: at a point, moored afloat, or beside a road a share of the way along it.
  public enum Spot: Sendable, Equatable {
    case point(x: Double, y: Double)
    case moored(x: Double, y: Double)
    case road(String, fraction: Double, side: Double)
  }

  /// A road's settings; nil leaves one as it is.
  public struct RoadSettings: Sendable, Equatable {
    public var name: String?
    public var from: String?
    public var to: String?
    public var roadClass: String?
    public var radius: Double?
    public var wiggle: Double?
    public var grade: String?
    public var maxGrade: Double?
    public var lift: Double?
    public var reach: Double?
    public var smoothing: Double?
    public var patched: Bool?
    public init() {}
  }

  /// A region's ground; nil leaves one as it is (or, painting, takes it from the region under the new one's middle).
  public struct RegionSettings: Sendable, Equatable {
    public var name: String?
    public var biome: String?
    public var base: Double?
    public var relief: Double?
    public var scale: Double?
    public var forest: Double?
    /// Its say where it overlaps other regions: 1 normally; painted land cover takes 4, so it rules where it's painted.
    public var weight: Double?
    public init() {}
  }

  /// A point of a coast ring as `aeolia.json` writes it: where, how the land meets the sea there, a cliff's height.
  public struct CoastRow: Sendable, Equatable {
    public var x: Double, y: Double, kind: String, height: Double?
    public init(x: Double, y: Double, kind: String, height: Double? = nil) {
      self.x = x
      self.y = y
      self.kind = kind
      self.height = height
    }
  }

  public struct BridgeSettings: Sendable, Equatable {
    public var bridgehead: String?
    public var foot: [Double]?
    public var heading: Double?
    public var kind: String?
    public var name: String?
    /// nil leaves it; `.some(nil)` clears it, keeping the climb's real heights.
    public var footElevation: Double??
    public init() {}
  }

  case addJunction(id: String, name: String, x: Double, y: Double, elevation: Double?)
  case moveJunction(String, x: Double, y: Double)
  case renameJunction(String, name: String)
  case setJunctionElevation(String, elevation: Double?)
  case removeJunction(String)

  case addRoad(name: String, from: String, to: String, path: [[Double]], settings: RoadSettings)
  case removeRoad(String)
  case setRoad(String, RoadSettings)
  case moveRoadPoint(road: String, index: Int, x: Double, y: Double)
  case insertRoadPoint(road: String, index: Int, x: Double, y: Double, radius: Double?)
  case removeRoadPoint(road: String, index: Int)
  case setRoadPoint(road: String, index: Int, radius: Double?, pin: Double?)

  case paintRegion(polygon: [[Double]], settings: RegionSettings)
  case setRegion(Pick, RegionSettings)
  case removeRegion(Pick)
  case moveRegionPoint(Pick, index: Int, x: Double, y: Double)
  case insertRegionPoint(Pick, index: Int, x: Double, y: Double)
  case removeRegionPoint(Pick, index: Int)

  case setTown(junction: String, kind: String)
  case removeTown(junction: String)
  case setCentre(junction: String, paving: String, metres: Double)

  case addLandmark(kind: String, name: String, spot: Spot, heading: Double?)
  case moveLandmark(Pick, spot: Spot, heading: Double?)
  case removeLandmark(Pick)

  case setBridge(island: String, BridgeSettings)

  case moveCoastPoint(index: Int, x: Double, y: Double)
  case insertCoastPoint(index: Int, x: Double, y: Double, kind: String, height: Double?)
  case removeCoastPoint(index: Int)
  /// nil leaves the kind or height as it is; a height only counts on a cliff.
  case setCoastPoint(index: Int, kind: String?, height: Double?)

  /// Ground eased to `level` metres inside `inner` km of a point, back to the land by `outer`: a town's or harbour's flat.
  case addFlat(name: String, x: Double, y: Double, inner: Double, outer: Double, level: Double)
  case removeFlat(Pick)
  /// Still water at `level` metres filling a polygon `[[x, y], …]`, its shore rising gently from it.
  case addLake(name: String, level: Double, polygon: [[Double]])
  case removeLake(Pick)

  /// Land off the coast with its own ring of coast points, joined to the island where it overlaps it.
  case addIslet(name: String, coast: [CoastRow])
  case removeIslet(Pick)

  /// A crest line `[[x, y, crest m], …]` the ground rises to, falling `slope` metres a km on its flanks; one point is a knoll.
  case addRidge(name: String, line: [[Double]], slope: Double)
  case removeRidge(Pick)
}
