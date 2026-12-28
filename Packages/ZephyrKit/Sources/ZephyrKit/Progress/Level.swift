import Foundation

/// Where a total of XP puts the rider: their level and how far through it they are.
nonisolated public struct Level: Codable, Hashable, Sendable {
  public let number: Int
  public let xp: Int
  /// XP where this level began and where the next begins (nil at the top).
  public let startXP: Int
  public let nextXP: Int?

  /// The first level costs 1,000 XP and each one after 500 more than the last, to level 50.
  public static let firstStep = 1000
  public static let stepGrowth = 500
  public static let maximum = 50

  public init(xp: Int) {
    let xp = max(0, xp)
    var number = 1
    while number < Self.maximum, Self.threshold(number + 1) <= xp { number += 1 }
    self.number = number
    self.xp = xp
    startXP = Self.threshold(number)
    nextXP = number < Self.maximum ? Self.threshold(number + 1) : nil
  }

  /// Total XP that reaches `level`.
  public static func threshold(_ level: Int) -> Int {
    let n = max(0, level - 1)
    return firstStep * n + stepGrowth * n * (n - 1) / 2
  }

  /// Share of the way to the next level, 0–1; 1 at the top.
  public var progress: Double {
    guard let nextXP, nextXP > startXP else { return 1 }
    return Double(xp - startXP) / Double(nextXP - startXP)
  }

  public var xpToNext: Int? { nextXP.map { $0 - xp } }
}
