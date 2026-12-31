// Ride/TurnChoice.swift
// ZephyrKit
//
// Riding free: the junction coming up as its turn cards show it, one card for each way on, as the ride engine's
// `ride_free_ride_turn_cards` hands it over. Data and the cards' rules only: the engine lays the road.

import Foundation

nonisolated public struct TurnChoice: Codable, Hashable, Sendable {
  /// One way on: the turn that takes it, how far it bends, where it leads and the road's first stretch to draw.
  public struct Branch: Codable, Hashable, Sendable {
    public var turn: Turn
    /// Radians off the road arriving, positive to the left.
    public var angle: Double
    public var road: String
    /// The junction at its far end: a village, a crossroads or a climb's top.
    public var towards: String?
    public var segment: SegmentStart?
    /// Its first 250 m, metres from the junction as [right, ahead] of the road arriving.
    public var shape: [[Double]]

    public init(turn: Turn, angle: Double, road: String, towards: String? = nil, segment: SegmentStart? = nil, shape: [[Double]] = []) {
      self.turn = turn
      self.angle = angle
      self.road = road
      self.towards = towards
      self.segment = segment
      self.shape = shape
    }

    /// The card's name: the road's, or where it leads when the road has none.
    public var title: String { road.isEmpty ? towards ?? "Road" : road }

    /// Under the name: the climb or sprint it starts, else where it leads.
    public var subtitle: String? {
      if let segment { return segment.name }
      return road.isEmpty ? nil : towards.map { "to \($0)" }
    }

    /// The arrow for how far it bends.
    public var symbol: String {
      if abs(angle) > 2.6 { return "arrow.uturn.down" }
      if abs(angle) < 0.35 { return "arrow.up" }
      if abs(angle) < 1.0 { return angle > 0 ? "arrow.up.left" : "arrow.up.right" }
      return angle > 0 ? "arrow.turn.up.left" : "arrow.turn.up.right"
    }
  }

  /// A timed climb or sprint that starts along a way on.
  public struct SegmentStart: Codable, Hashable, Sendable {
    public var name: String
    public var kind: Segment.Kind

    public init(name: String, kind: Segment.Kind) {
      self.name = name
      self.kind = kind
    }
  }

  public var junction: String
  public var toJunctionM: Double
  /// The way on is laid already, as chosen: the rider is within sight of the junction.
  public var locked: Bool
  public var chosen: Int
  /// Left to right.
  public var branches: [Branch]

  /// The cards show from this far out: about a minute to choose, then the way chosen until the junction.
  public static let leadM = 750.0

  public init(junction: String, toJunctionM: Double, locked: Bool = false, chosen: Int = 0, branches: [Branch]) {
    self.junction = junction
    self.toJunctionM = toJunctionM
    self.locked = locked
    self.chosen = chosen
    self.branches = branches
  }

  /// From the engine's JSON; nil for its `null` (no junction ahead).
  public init?(engineJSON data: Data) {
    guard let choice = try? JSONDecoder().decode(TurnChoice.self, from: data) else { return nil }
    self = choice
  }

  /// Only at a fork, and only near it: a road with one way on needs no card.
  public var shows: Bool { branches.count > 1 && toJunctionM > 0 && toJunctionM <= Self.leadM }

  public var chosenBranch: Branch? { branches.indices.contains(chosen) ? branches[chosen] : nil }

  /// The turn for the card beside the chosen one; nil once laid or at the end of the row.
  public func step(left: Bool) -> Turn? {
    let next = chosen + (left ? -1 : 1)
    guard !locked, branches.indices.contains(next) else { return nil }
    return branches[next].turn
  }
}
