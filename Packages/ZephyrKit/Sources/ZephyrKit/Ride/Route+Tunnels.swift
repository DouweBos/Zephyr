import Foundation

/// A stretch of a route under ground, portal to portal in route metres (spec/composites/tunnels.md).
nonisolated public struct TunnelStretch: Hashable, Sendable {
  public let startM: Double
  public let endM: Double
  /// The engine's portal and lining style, `rock` or `masonry`, carried back to it unread.
  public let style: String
  public let name: String?

  public init(startM: Double, endM: Double, style: String = "rock", name: String? = nil) {
    self.startM = startM
    self.endM = endM
    self.style = style
    self.name = name
  }

  public var lengthM: Double { endM - startM }
}

nonisolated extension Route {
  /// The tunnel `distanceM` is in, wrapped onto a lap.
  public func tunnel(at distanceM: Double) -> TunnelStretch? {
    let d = wrap(distanceM)
    return tunnels.first { d >= $0.startM && d <= $0.endM }
  }
}
