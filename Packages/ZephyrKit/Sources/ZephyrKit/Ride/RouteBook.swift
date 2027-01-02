import Foundation
import Synchronization

/// Zephyr Ride's route library as the ride engine lists it (the level's routes.json): Aeolia's loops, then the classic
/// climbs. The app installs the engine's list once; events, achievements and the companion read it from here.
nonisolated public enum RouteBook {
  private static let state = Mutex<(load: (@Sendable () -> [Route])?, routes: [Route]?)>((nil, nil))
  private static let imported = Mutex<[Route]>([])
  private static let offeredRule = Mutex<(@Sendable (String) -> Bool)?>(nil)

  /// Which library routes can be ridden now: offline, only those whose world tiles are on the device
  /// (spec/composites/world-tiles.md). Every route until one is installed.
  public static func installOffered(_ isOffered: @escaping @Sendable (String) -> Bool) {
    offeredRule.withLock { $0 = isOffered }
  }

  /// Where the library comes from; read the first time it's asked for, again after the next install.
  public static func install(_ load: @escaping @Sendable () -> [Route]) {
    state.withLock { $0 = (load, nil) }
  }

  /// Whether a library has been installed.
  public static var isInstalled: Bool { state.withLock { $0.load != nil } }

  /// Every library route, in the library's order; empty before an install.
  public static var all: [Route] {
    state.withLock { state in
      if let routes = state.routes { return routes }
      let routes = state.load?() ?? []
      if state.load != nil { state.routes = routes }
      return routes
    }
  }

  /// The loops round Aeolia itself, without the classic climbs.
  public static var aeolia: [Route] { all.filter { $0.style != .classic } }
  public static var classics: [Route] { all.filter { $0.style == .classic } }

  /// The rider's imported routes as the engine built them, each time their islands change.
  public static func installImported(_ routes: [Route]) { imported.withLock { $0 = routes } }

  /// Every route there is to ride: the library's and the imported routes.
  public static var rideable: [Route] { all + imported.withLock { $0 } }

  /// The routes that can be ridden now: the library's the offered rule lets through, and every imported one.
  public static var offered: [Route] {
    let isOffered = offeredRule.withLock { $0 }
    return (isOffered.map { rule in all.filter { rule($0.id) } } ?? all) + imported.withLock { $0 }
  }

  public static func route(id: String) -> Route? { all.first { $0.id == id } ?? imported.withLock { $0 }.first { $0.id == id } }
}
