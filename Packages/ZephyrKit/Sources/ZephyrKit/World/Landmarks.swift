import Foundation

/// A building or banner you steer by: the Seven Mills, the lighthouse, the belfry, the fort, the beacon, the arches
/// over the sprints and the climbs with their lines on the road and distance boards, the boats in the harbours.
nonisolated public struct Landmark: Hashable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    case windmill, lighthouse, belfry, chapel, beacon, fort, refuge, marketHall, sprintBanner, climbBanner, boat
    /// A segment's distance-to-go board in the verge, and the lines painted across the road at its start and finish.
    case segmentBoard, startLine, finishLine
    /// A climb's distance board each kilometre: the kilometres to the top and the gradient of the next.
    case kilometreBoard

    /// Ground it covers, as a radius in metres: roads keep this far plus their verge from its middle.
    public var footprintM: Double {
      switch self {
      case .windmill: 8
      case .lighthouse: 4
      case .belfry: 15
      case .chapel: 8
      case .beacon: 5
      case .fort: 30
      case .refuge: 7
      case .marketHall: 11
      case .sprintBanner, .climbBanner, .boat, .segmentBoard, .startLine, .finishLine, .kilometreBoard: 0
      }
    }

    /// Spans the road, posts in its verges.
    public var spansRoad: Bool { [.sprintBanner, .climbBanner, .startLine, .finishLine].contains(self) }
  }

  public let kind: Kind
  public let name: String
  public let x: Double
  public let y: Double
  /// Radians counter-clockwise from east, along the road it stands by: its front, toward the road, is on the left.
  public let heading: Double
  /// For banners and lines, the road's half-width there, metres.
  public var spanM = 0.0
  /// For a segment board, the metres to the finish it reads; a kilometre board reads them in whole kilometres.
  public var metresToGo = 0
  /// For a kilometre board, the gradient of the kilometre ahead.
  public var grade = 0.0
}

extension Landmark {
  /// Every landmark on Aeolia and the islands off it, imported routes' included.
  public static var aeolia: [Landmark] { memo.value(for: .aeolia, build: LandmarkLayout.place(on:)) }
  private static let memo = WorldMemo<[Landmark]>()
  /// Segment boards stand this far before a finish, where the segment is long enough to read them.
  public static let boardMetres = [1000, 500, 200, 100]
}

/// Where the landmarks go: by a road, a share of the way along it and to one side, pushed clear of every road.
enum LandmarkLayout {
  enum Spot {
    /// At a point, km, facing `heading`.
    case point(Double, Double, heading: Double)
    /// Beside a road, `fraction` of the way from its start, `side` metres right of it (negative: left).
    case road(String, Double, side: Double)
    /// Afloat off the coast at a point, km.
    case moored(Double, Double, heading: Double)
  }

  /// The design's landmarks: the Seven Mills along the Mill Canal and mills at the polder villages, the lighthouse,
  /// the belfry and market hall, the chapel, the beacon, the fort, the refuge, and boats in the harbours.
  static let plan: [(Landmark.Kind, String, Spot)] = AeoliaDesign.aeolia.landmarks.compactMap { mark in
    guard let kind = Landmark.Kind(rawValue: mark.kind) else { return nil }
    if let p = mark.point { return (kind, mark.name, .point(p[0], p[1], heading: mark.heading ?? 0)) }
    if let p = mark.moored { return (kind, mark.name, .moored(p[0], p[1], heading: mark.heading ?? 0)) }
    guard let road = mark.road else { return nil }
    return (kind, mark.name, .road(road, mark.fraction ?? 0.5, side: mark.side ?? 0))
  }

  /// Clear ground between a building's footprint and a road's verge, metres.
  static let clearanceM = 3.0

  static func place(on map: WorldMap) -> [Landmark] {
    planned(on: map) + map.segments.flatMap { marks(for: $0, on: map) }
  }

  static var boardMetres: [Int] { Landmark.boardMetres }
  /// A board stands this far past the road's edge.
  static let boardVergeM = 1.6

  /// A segment's arches (sprints and climbs) and lines at its start and finish, and its distance boards. A reverse
  /// shares its arches and lines with the forward way.
  static func marks(for segment: Segment, on map: WorldMap) -> [Landmark] {
    let road = map.roads[segment.road]
    let toward = { (metres: Double) in segment.forward ? segment.endM - metres : segment.endM + metres }
    let kilometres = segment.kilometres(on: road).map { km -> Landmark in
      let at = segment.forward ? segment.startM + km.startM : segment.startM - km.startM
      var board = mark(.kilometreBoard, "\(segment.name), \(km.kmToGo) km to the top", road: road, metres: at, forward: segment.forward,
                       side: road.halfWidth(at: at) + boardVergeM)
      board.metresToGo = km.kmToGo * 1000
      board.grade = km.grade
      return board
    }
    // The 100 m board is for sprints' last jump; a kilometre board stands where the 1000 m one would.
    var out = kilometres + boardMetres.filter {
      Double($0) < segment.lengthM * 0.8 && ($0 > 100 || segment.kind == .sprint) && !($0 == 1000 && !kilometres.isEmpty)
    }.map { metres -> Landmark in
      let at = toward(Double(metres))
      var board = mark(.segmentBoard, "\(segment.name), \(metres) m to go", road: road, metres: at, forward: segment.forward,
                       side: road.halfWidth(at: at) + boardVergeM)
      board.metresToGo = metres
      return board
    }
    guard !segment.id.hasSuffix("-reverse") else { return out }
    let arch: Landmark.Kind? = segment.kind == .sprint ? .sprintBanner : segment.kind == .climb ? .climbBanner : nil
    for (metres, name, line) in [(segment.startM, segment.name, Landmark.Kind.startLine),
                                 (segment.endM, "\(segment.name) finish", Landmark.Kind.finishLine)] {
      if let arch { out.append(mark(arch, name, road: road, metres: metres, forward: segment.forward, side: 0)) }
      var paint = mark(line, "\(name) line", road: road, metres: metres, forward: segment.forward, side: 0)
      // As wide as the segment's own road, where a sector narrows to a track.
      let inward = (line == .startLine) == segment.forward ? 3.0 : -3.0
      paint.spanM = road.halfWidth(at: metres + inward)
      out.append(paint)
    }
    return out
  }

  /// On a road at `metres` from its `from` end, facing the way the segment is ridden, `side` metres to its right.
  static func mark(_ kind: Landmark.Kind, _ name: String, road: Road, metres: Double, forward: Bool, side: Double) -> Landmark {
    let i = min(road.samples.count - 2, max(0, Int(metres / Route.spacing))), t = metres / Route.spacing - Double(i)
    let a = road.samples[i], b = road.samples[i + 1]
    let heading = atan2(b.y - a.y, b.x - a.x) + (forward ? 0 : .pi)
    let x = a.x + (b.x - a.x) * t + sin(heading) * side, y = a.y + (b.y - a.y) * t - cos(heading) * side
    var mark = Landmark(kind: kind, name: name, x: x, y: y, heading: heading)
    if kind.spansRoad { mark.spanM = road.halfWidth(at: metres) }
    return mark
  }

  static func planned(on map: WorldMap) -> [Landmark] {
    plan.compactMap { kind, name, spot in
      switch spot {
      case let .point(x, y, heading):
        return clear(Landmark(kind: kind, name: name, x: x * 1000, y: y * 1000, heading: heading), on: map, push: nil)
      case let .moored(x, y, heading):
        return Landmark(kind: kind, name: name, x: x * 1000, y: y * 1000, heading: heading)
      case let .road(roadName, fraction, side):
        guard let road = map.roads.first(where: { $0.name == roadName }) else { return nil }
        let metres = fraction * road.lengthM
        let i = min(road.samples.count - 2, Int(metres / Route.spacing))
        let a = road.samples[i], b = road.samples[i + 1]
        let heading = atan2(b.y - a.y, b.x - a.x)
        // Right of the direction of travel.
        let right = (x: sin(heading), y: -cos(heading))
        var mark = Landmark(kind: kind, name: name, x: a.x + right.x * side, y: a.y + right.y * side, heading: heading)
        if kind.spansRoad {
          mark.spanM = road.halfWidth(at: metres)
          return mark
        }
        let sign = side < 0 ? -1.0 : 1.0
        // Turned to face the road from either side.
        if side < 0 { mark = Landmark(kind: kind, name: name, x: mark.x, y: mark.y, heading: heading + .pi) }
        return clear(mark, on: map, push: (right.x * sign, right.y * sign))
      }
    }
  }

  /// Moves a building out from the road, 2 m at a time, until its footprint is clear of every road's verge.
  private static func clear(_ mark: Landmark, on map: WorldMap, push: (x: Double, y: Double)?) -> Landmark {
    var mark = mark
    for _ in 0..<40 {
      guard let hit = map.nearestRoad(x: mark.x, y: mark.y),
            hit.distanceM < mark.kind.footprintM + hit.surface.vergeM(halfWidth: hit.halfWidth) + hit.pathVergeM + clearanceM else { break }
      // Away from the road that's in the way when there's no road to stand by.
      let away = push ?? (x: sin(hit.heading) * hit.side, y: -cos(hit.heading) * hit.side)
      mark = Landmark(kind: mark.kind, name: mark.name, x: mark.x + away.x * 2, y: mark.y + away.y * 2, heading: mark.heading)
    }
    return mark
  }
}
