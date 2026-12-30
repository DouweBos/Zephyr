// Trainer/RideDevices.swift
// ZephyrKit
//
// Where a ride's power came from and the devices it was ridden with, as the engine records them on the activity.

import Foundation

/// What supplied a ride's power: the trainer or a power meter on the bike, by name.
nonisolated public struct PowerSource: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Sendable { case trainer, powerMeter }
  public var kind: Kind
  public var name: String

  public init(kind: Kind, name: String) {
    self.kind = kind
    self.name = name
  }
}

/// A device a ride was recorded with, by name, for its FIT file's device info.
nonisolated public struct RideDevice: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Sendable { case trainer, powerMeter, cadence, heartRate }
  public var kind: Kind
  public var name: String

  public init(kind: Kind, name: String) {
    self.kind = kind
    self.name = name
  }

  public init(_ source: PowerSource) {
    self.init(kind: source.kind == .trainer ? .trainer : .powerMeter, name: source.name)
  }
}
