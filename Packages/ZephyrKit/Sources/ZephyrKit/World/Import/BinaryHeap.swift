import Foundation

/// A min-heap on an array: the route search's open set, cheapest first.
nonisolated struct BinaryHeap<Element: Sendable>: Sendable {
  private var items: [(priority: Double, element: Element)] = []

  var isEmpty: Bool { items.isEmpty }
  var count: Int { items.count }

  mutating func push(_ element: Element, priority: Double) {
    items.append((priority, element))
    var child = items.count - 1
    while child > 0 {
      let parent = (child - 1) / 2
      guard items[child].priority < items[parent].priority else { break }
      items.swapAt(child, parent)
      child = parent
    }
  }

  mutating func pop() -> (priority: Double, element: Element)? {
    guard !items.isEmpty else { return nil }
    items.swapAt(0, items.count - 1)
    let top = items.removeLast()
    var parent = 0
    while true {
      let left = 2 * parent + 1, right = left + 1
      var smallest = parent
      if left < items.count, items[left].priority < items[smallest].priority { smallest = left }
      if right < items.count, items[right].priority < items[smallest].priority { smallest = right }
      guard smallest != parent else { break }
      items.swapAt(parent, smallest)
      parent = smallest
    }
    return top
  }
}
