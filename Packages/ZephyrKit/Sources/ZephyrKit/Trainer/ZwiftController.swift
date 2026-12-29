import Foundation

/// Zwift Click and Zwift Play over Bluetooth, for interoperability only, from the community's reverse-engineered notes
/// (spec/components/hardware-shifters.md): the plain "RideOn" handshake, then a type byte and protobuf-style varint
/// fields per notification, and haptics. Best effort: Zwift publishes none of this, and the encrypted handshake isn't spoken.
nonisolated public enum ZwiftController {
  public static let service = "00000001-19CA-4651-86E5-FA29DCDD09D1"
  /// Button notifications.
  public static let measurement = "00000002-19CA-4651-86E5-FA29DCDD09D1"
  /// Where the handshake is written.
  public static let controlPoint = "00000003-19CA-4651-86E5-FA29DCDD09D1"
  /// The handshake's reply.
  public static let response = "00000004-19CA-4651-86E5-FA29DCDD09D1"
  public static let manufacturerID: UInt16 = 0x094A
  /// "RideOn": written alone, the controller answers in kind and sends its buttons unencrypted.
  public static let handshake = Data("RideOn".utf8)

  public enum Kind: Hashable, Sendable {
    case click, playLeft, playRight

    public var name: String {
      switch self {
      case .click: "Zwift Click"
      case .playLeft: "Zwift Play (left)"
      case .playRight: "Zwift Play (right)"
      }
    }
  }

  public enum Message: Hashable, Sendable {
    /// The buttons held now, mapped onto controller buttons.
    case buttons(Set<ControllerButton>)
    case idle
    case other(UInt8)
  }

  /// Manufacturer data: Zwift's company id, little-endian, then the device type (2 Play right, 3 Play left, 9 Click).
  public static func kind(manufacturerData data: Data) -> Kind? {
    let bytes = [UInt8](data)
    guard bytes.count >= 3, UInt16(bytes[0]) | UInt16(bytes[1]) << 8 == manufacturerID else { return nil }
    switch bytes[2] {
    case 2: return .playRight
    case 3: return .playLeft
    case 9: return .click
    default: return nil
    }
  }

  public static func isHandshakeReply(_ data: Data) -> Bool { data.starts(with: handshake) }

  /// Which side of the controller buzzes.
  public enum Side: UInt8, Sendable { case left = 0, right = 1, both = 2 }

  /// A gear change's buzz on a Play: a wave of strengths, 0 strongest to 127 off.
  public static let shiftWave: [UInt8] = [0, 100, 100, 0]

  /// Haptics (op code 0x12), written to the control point: a protobuf-style header, the side, then 0x22 and a wave of
  /// 1–15 strengths played as it's sent.
  public static func vibrate(wave: [UInt8] = shiftWave, side: Side = .both) -> Data {
    let wave = Array(wave.prefix(15))
    let parameters: [UInt8] = [0x08, side.rawValue, 0x10, 0x00, 0x22, UInt8(wave.count)] + wave
    return Data([0x12, 0x12, UInt8(parameters.count + 2), 0x0A, UInt8(parameters.count)] + parameters)
  }

  /// One notification: 0x37 a Click's two buttons, 0x07 a Play side's, 0x15 the once-a-second idle message.
  public static func parse(_ data: Data) -> Message? {
    guard let type = data.first else { return nil }
    let fields = varints(data.dropFirst())
    // A button reads 0 while pressed; one missing from the message isn't.
    func pressed(_ field: Int) -> Bool { fields[field] == 0 }
    switch type {
    case 0x37:
      var held = Set<ControllerButton>()
      if pressed(1) { held.insert(.rightShoulder) }
      if pressed(2) { held.insert(.leftShoulder) }
      return .buttons(held)
    case 0x07:
      let left = fields[1] == 1
      let map: [(Int, ControllerButton)] = left
        ? [(2, .dpadUp), (3, .dpadLeft), (4, .dpadRight), (5, .dpadDown), (7, .leftShoulder)]
        : [(2, .y), (3, .x), (4, .a), (5, .b), (7, .rightShoulder)]
      return .buttons(Set(map.filter { pressed($0.0) }.map(\.1)))
    case 0x15:
      return .idle
    default:
      return .other(type)
    }
  }

  /// Varint fields by number (wire type 0); a field of another wire type ends the read.
  static func varints(_ bytes: Data) -> [Int: UInt64] {
    var fields: [Int: UInt64] = [:]
    var iterator = bytes.makeIterator()
    func varint() -> UInt64? {
      var value: UInt64 = 0, shift: UInt64 = 0
      while let byte = iterator.next() {
        value |= UInt64(byte & 0x7F) << shift
        if byte & 0x80 == 0 { return value }
        shift += 7
        if shift > 63 { return nil }
      }
      return nil
    }
    while let tag = varint() {
      guard tag & 0x07 == 0, let value = varint() else { break }
      fields[Int(tag >> 3)] = value
    }
    return fields
  }
}
