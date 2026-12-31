import Foundation

/// Your segment results as Zephyr Ride's server keeps them (`GET /api/world/segments`): your best on each segment with
/// its trace, which the ride engine replays as a ghost, and each segment's leaderboard (spec/composites/segment-ghost.md).
public struct SegmentsAnswer: Codable, Hashable, Sendable {
  public struct Best: Codable, Hashable, Sendable {
    public var seconds: Double
    public var riddenAt: String
    public var erg: Bool
    /// Seconds elapsed at each hundredth of the segment.
    public var trace: [Double]

    public init(seconds: Double, riddenAt: String, erg: Bool, trace: [Double]) {
      self.seconds = seconds
      self.riddenAt = riddenAt
      self.erg = erg
      self.trace = trace
    }
  }

  /// A rider's best on a segment's leaderboard, the island's riders among the real ones; `you` marks yours.
  public struct BoardEntry: Codable, Hashable, Sendable {
    public var name: String
    public var seconds: Double
    public var you: Bool?

    public init(name: String, seconds: Double, you: Bool? = nil) {
      self.name = name
      self.seconds = seconds
      self.you = you
    }
  }

  public struct Segment: Codable, Hashable, Sendable {
    public var segmentID: String
    public var best: Best?
    /// Fastest first.
    public var board: [BoardEntry]

    public init(segmentID: String, best: Best?, board: [BoardEntry] = []) {
      self.segmentID = segmentID
      self.best = best
      self.board = board
    }

    enum CodingKeys: String, CodingKey { case segmentID, best, board }

    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      segmentID = try c.decode(String.self, forKey: .segmentID)
      best = try c.decodeIfPresent(Best.self, forKey: .best)
      board = try c.decodeIfPresent([BoardEntry].self, forKey: .board) ?? []
    }
  }

  public var segments: [Segment]

  public init(segments: [Segment]) {
    self.segments = segments
  }
}

extension ZephyrAPI {
  /// The signed-in rider's segment bests, with their traces, and each segment's leaderboard; only `route`'s with one.
  public func worldSegments(route: String? = nil) async throws -> SegmentsAnswer {
    try await get(route.map { "api/world/segments?route=\($0)" } ?? "api/world/segments")
  }
}
