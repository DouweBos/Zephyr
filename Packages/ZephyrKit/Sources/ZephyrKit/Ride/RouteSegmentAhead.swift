import Foundation

extension Route {
  /// The next segment whose start line is ahead of `distance` (route metres, laps included) and how far off it is; round
  /// a loop the first one comes round again.
  public func segmentAhead(of distance: Double) -> (segment: RouteSegment, metres: Double)? {
    guard !segments.isEmpty else { return nil }
    guard isLoop, lengthM > 0 else {
      return segments.first { $0.startM > distance }.map { ($0, $0.startM - distance) }
    }
    let lap = (distance / lengthM).rounded(.down) * lengthM, into = distance - lap
    if let next = segments.first(where: { $0.startM > into }) { return (next, next.startM - into) }
    return segments.first.map { ($0, $0.startM + lengthM - into) }
  }
}
