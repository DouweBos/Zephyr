import Foundation
import ZephyrKitTestDesign
@testable import ZephyrKit

/// The route library for ZephyrKit's tests: main's bridged routes.json, built through the Swift world on the frozen
/// design the goldens compare the engine against (the app takes its library from the engine, `ride_engine_routes`).
enum TestRoutes {
  static let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../Fixtures/routes-bridged.json").standardizedFileURL
  /// The design the tests read: `ZephyrKitTestDesign` points ZephyrKit at it as the tests load.
  static let linked = zephyr_frozen_design_linked()

  struct Entry: Decodable {
    let id: String
    let name: String
    let style: RouteStyle
    let stops: [String]
  }

  private static let installed: Void = {
    _ = linked
    let routes = build()
    RouteBook.install { routes }
  }()

  /// Installs the library into `RouteBook`, once.
  static func install() { _ = installed }

  static var all: [Route] { install(); return RouteBook.all }
  static var aeolia: [Route] { install(); return RouteBook.aeolia }
  static var classics: [Route] { install(); return RouteBook.classics }
  static var rideable: [Route] { install(); return RouteBook.rideable }
  static func route(id: String) -> Route? { install(); return RouteBook.route(id: id) }
  /// routes.json's entries, in its order.
  static var plans: [Entry] { entries() }
  /// The ids of routes.json, in its order.
  static var ids: [String] { entries().map(\.id) }

  private static func entries() -> [Entry] {
    struct File: Decodable { let routes: [Entry] }
    return (try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)).routes) ?? []
  }

  /// A loop from the roads between its stops, a classic climb from its bridgehead up and back, as the engine does.
  private static func build(world: WorldMap = .aeolia) -> [Route] {
    entries().compactMap { entry in
      if entry.style == .classic, let island = world.islands.first(where: { $0.id == entry.stops.first }) {
        return classic(island, world: world)
      }
      guard let traversals = world.traversals(through: entry.stops) else { return nil }
      var route = world.route(id: entry.id, name: entry.name, style: entry.style, through: traversals, isLoop: true)
      route.traversals = traversals
      return route
    }
  }

  static func classic(_ island: ClimbIsland, world: WorldMap = .aeolia) -> Route? {
    guard let bridge = world.roads.first(where: { $0.from == island.bridgehead && $0.to == island.footJunction }),
          let climb = world.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction })
    else { return nil }
    let traversals = [Traversal(road: bridge.id, forward: true), Traversal(road: climb.id, forward: true),
                      Traversal(road: climb.id, forward: false), Traversal(road: bridge.id, forward: false)]
    var route = world.route(id: island.id, name: island.climb.name, style: .classic, through: traversals, isLoop: true)
    route.traversals = traversals
    return route
  }
}
