import Foundation
import Synchronization

/// A value worked out once per world and kept until the world is rebuilt with other imported routes.
nonisolated public final class WorldMemo<Value: Sendable>: Sendable {
  private let state = Mutex<(world: WorldMap, value: Value)?>(nil)

  public init() {}

  public func value(for world: WorldMap, build: (WorldMap) -> Value) -> Value {
    if let kept = state.withLock({ $0 }), kept.world === world { return kept.value }
    let value = build(world)
    state.withLock { $0 = (world, value) }
    return value
  }
}
