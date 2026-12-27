import Foundation

/// What kind of road it is, so each place reads as its own: its width, its markings and what lines its edges.
nonisolated public enum RoadClass: String, CaseIterable, Sendable, Decodable {
  /// A polder main road or town street: two lanes, red cycle lanes, kerbs and a brick footpath.
  case boulevard
  /// A two-lane country road: a faded centre line, the tarmac fraying into a stony shoulder.
  case country
  /// A narrow lane with no centre line between grass verges, hedgerows or dry-stone walls.
  case lane
  /// A mountain pass: no cycle lane, edge lines, parapets on the drop side, rock above, snow poles up high.
  case pass
  /// A coast road: edge lines, a gravel shoulder, a low wall or rail on the sea side.
  case coast
  /// A single lane along the top of a dyke, grass falling away to the polder.
  case dyke

  /// Half the carriageway's width, metres.
  public var halfWidth: Double {
    switch self {
    case .boulevard: WorldMap.roadHalfWidth
    case .country: 3.0
    case .lane: 2.1
    case .pass: 2.9
    case .coast: 3.3
    case .dyke: 1.9
    }
  }

  /// Its index in the road mesh's packed uv (RoadProfile.packedU), the same in both renderers.
  public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
