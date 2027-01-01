import Foundation

nonisolated extension Route {
  /// The route as the ride engine reads it (ride_core's `route_json`): points, surfaces, tunnels, segments, junctions,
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
      "tunnels": tunnels.map { t -> [String: Any] in
        var o: [String: Any] = ["startM": t.startM, "endM": t.endM, "style": t.style]
        if let name = t.name { o["name"] = name }
        return o
      },
      "junctionsM": junctionsM,
      "portalsM": portalsM,
      "profileLiftsM": profileLiftsM,
      "traversals": traversals.map { ["road": $0.road, "forward": $0.forward] as [String: Any] },
      "turnaroundsM": turnaroundsM,
      "track": track.flatMap { [Double($0.x), Double($0.y)] },
      "roomRight": roomRight.map(Double.init),
      "roomLeft": roomLeft.map(Double.init),
    ]
  }
}

nonisolated extension Route {
  /// A route as the ride engine hands it over (`ride_engine_route`, ride_core's `route_json`); nil when it isn't one.
  public init?(engineJSON data: Data) {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let id = o["id"] as? String, let rows = o["points"] as? [[Double]], rows.count > 1, rows.allSatisfy({ $0.count == 6 })
    else { return nil }
    let numbers = { (key: String) in (o[key] as? [NSNumber])?.map(\.doubleValue) ?? [] }
    let points = rows.map { RoutePoint(distanceM: $0[0], x: $0[1], y: $0[2], elevationM: $0[3], grade: $0[4], heading: $0[5]) }
    let flat = numbers("track")
    let track = stride(from: 0, to: flat.count - 1, by: 2).map { SIMD2(Float(flat[$0]), Float(flat[$0 + 1])) }
    self.init(id: id, name: o["name"] as? String ?? id, style: RouteStyle(rawValue: o["style"] as? String ?? "") ?? .flats,
              isLoop: o["isLoop"] as? Bool ?? false, points: points, track: track)
    let surface = { (name: Any?) in RoadSurface.named(name as? String ?? "") ?? .asphalt }
    surfaces = (o["surfaces"] as? [[String: Any]] ?? []).map {
      SurfaceStretch(startM: $0["startM"] as? Double ?? 0, endM: $0["endM"] as? Double ?? 0, surface: surface($0["surface"]),
                     name: $0["name"] as? String, halfWidth: $0["halfWidth"] as? Double ?? WorldMap.roadHalfWidth)
    }
    segments = (o["segments"] as? [[String: Any]] ?? []).compactMap { s in
      guard let g = s["segment"] as? [String: Any], let segmentID = g["id"] as? String,
            let kind = Segment.Kind(rawValue: g["kind"] as? String ?? "") else { return nil }
      let segment = Segment(id: segmentID, name: g["name"] as? String ?? segmentID, kind: kind, road: g["road"] as? Int ?? 0,
                            startM: g["startM"] as? Double ?? 0, endM: g["endM"] as? Double ?? 0, gainM: g["gainM"] as? Double ?? 0,
                            averageGrade: g["averageGrade"] as? Double ?? 0, surface: surface(g["surface"]))
      return RouteSegment(segment: segment, startM: s["startM"] as? Double ?? 0, endM: s["endM"] as? Double ?? 0)
    }
    tunnels = (o["tunnels"] as? [[String: Any]] ?? []).map {
      TunnelStretch(startM: $0["startM"] as? Double ?? 0, endM: $0["endM"] as? Double ?? 0,
                    style: $0["style"] as? String ?? "rock", name: $0["name"] as? String)
    }
    junctionsM = numbers("junctionsM")
    portalsM = numbers("portalsM")
    profileLiftsM = numbers("profileLiftsM")
    traversals = (o["traversals"] as? [[String: Any]] ?? []).compactMap { t in
      (t["road"] as? Int).map { Traversal(road: $0, forward: t["forward"] as? Bool ?? true) }
    }
    turnaroundsM = numbers("turnaroundsM")
    roomRight = numbers("roomRight").map(Float.init)
    roomLeft = numbers("roomLeft").map(Float.init)
  }
}
