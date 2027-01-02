import Foundation

/// The route picker's chips: every route, one style, or routes with a real stretch of gravel or cobbles.
nonisolated public enum RouteFilter: Hashable, Sendable, Identifiable {
  case all
  case style(RouteStyle)
  case surface(RoadSurface)

  /// A village centre's paving shouldn't make a route "cobbled": it needs this much of the surface.
  public static let surfaceMinimumM = 1_000.0
  public static let surfaces: [RoadSurface] = [.gravel, .cobbles]

  public var id: String {
    switch self {
    case .all: "all"
    case .style(let style): style.rawValue
    case .surface(let surface): "surface-\(surface.rawValue)"
    }
  }

  public var title: String {
    switch self {
    case .all: "All"
    case .style(let style): style.title
    case .surface(let surface): surface.isGravel ? "Gravel" : surface.title
    }
  }

  public var style: RouteStyle? {
    if case .style(let style) = self { style } else { nil }
  }

  public func matches(_ route: Route) -> Bool {
    switch self {
    case .all: true
    case .style(let style): route.style == style
    case .surface(let surface):
      // Gravel counts every grade together.
      route.surfaceShares.filter { surface.isGravel ? $0.surface.isGravel : $0.surface == surface }
        .reduce(0) { $0 + $1.metres } >= Self.surfaceMinimumM
    }
  }
}
