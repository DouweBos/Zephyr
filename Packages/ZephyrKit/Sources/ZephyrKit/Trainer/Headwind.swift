import Foundation

/// Wahoo's KICKR Headwind fan over Bluetooth: one vendor characteristic takes 4-byte commands and sends the fan's
/// state about once a second. Unofficial: from community implementations that agree (see the smart fan engine spec).
nonisolated public enum Headwind {
  public static let service = "A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B"
  public static let characteristic = "A026E038-0A7D-4AB3-97FA-F1500F9FEB8B"
  /// The fan advertises no services, only its name.
  public static let namePrefix = "HEADWIND"

  public enum Mode: UInt8, Sendable {
    case off = 1, heartRate, speed, manual, sleep
  }

  public static func isHeadwind(named name: String?) -> Bool {
    name?.uppercased().hasPrefix(namePrefix) == true
  }

  /// A speed is taken only in manual mode.
  public static func mode(_ mode: Mode) -> Data { Data([0x04, mode.rawValue, 0x00, 0x00]) }

  public static func speed(_ percent: Int) -> Data { Data([0x02, UInt8(min(max(percent, 0), 100)), 0x00, 0x00]) }

  /// The commands that take the fan to `percent`: manual mode first unless it's already there; 0 turns it off.
  public static func commands(for percent: Int, from current: Mode?) -> [Data] {
    guard percent > 0 else { return [mode(.off)] }
    return (current == .manual ? [] : [mode(.manual)]) + [speed(percent)]
  }

  /// The fan's cyclic state report, `FD 01 <percent> <mode>`.
  public struct State: Equatable, Sendable {
    public let percent: Int
    public let mode: Mode?
  }

  public static func parseState(_ data: Data) -> State? {
    let bytes = [UInt8](data)
    guard bytes.count >= 4, bytes[0] == 0xFD, bytes[1] == 0x01 else { return nil }
    return State(percent: Int(bytes[2]), mode: Mode(rawValue: bytes[3]))
  }
}
