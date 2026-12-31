import Foundation

/// Your segment results as Zephyr Ride's server keeps them (`GET /api/world/segments`): your best on each segment with
/// its trace, which the ride engine replays as a ghost (spec/composites/segment-ghost.md).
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

  public struct Segment: Codable, Hashable, Sendable {
    public var segmentID: String
    public var best: Best?

    public init(segmentID: String, best: Best?) {
      self.segmentID = segmentID
      self.best = best
    }
  }

  public var segments: [Segment]

  public init(segments: [Segment]) {
    self.segments = segments
  }
}

extension ZephyrAPI {
  /// The signed-in rider's segment bests, with their traces.
  public func worldSegments() async throws -> SegmentsAnswer {
    try await get("api/world/segments")
  }
}
