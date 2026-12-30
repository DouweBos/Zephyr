import Foundation

extension Route {
  /// The route as the ride engine reads it (ride_core's `route_json`): points, surfaces, segments, junctions,
  /// traversals, turnarounds, and the drawn line with the room either side of it.
  public var engineJSON: [String: Any] {
    [
      "id": id, "name": name, "isLoop": isLoop,
      "points": points.map { [$0.distanceM, $0.x, $0.y, $0.elevationM, $0.grade, $0.heading] },
      "surfaces": surfaces.map { s -> [String: Any] in
        var o: [String: Any] = ["startM": s.startM, "endM": s.endM, "surface": String(describing: s.surface), "halfWidth": s.halfWidth]
        if let name = s.name { o["name"] = name }
        return o
      },
      "segments": segments.map { s -> [String: Any] in
        let g = s.segment
        return ["startM": s.startM, "endM": s.endM,
                "segment": ["id": g.id, "name": g.name, "kind": g.kind.rawValue, "road": g.road, "startM": g.startM, "endM": g.endM,
                            "gainM": g.gainM, "averageGrade": g.averageGrade, "surface": String(describing: g.surface)] as [String: Any]]
      },
      "junctionsM": junctionsM,
      "traversals": traversals.map { ["road": $0.road, "forward": $0.forward] as [String: Any] },
      "turnaroundsM": turnaroundsM,
      "track": track.flatMap { [Double($0.x), Double($0.y)] },
      "roomRight": roomRight.map(Double.init),
      "roomLeft": roomLeft.map(Double.init),
    ]
  }
}
