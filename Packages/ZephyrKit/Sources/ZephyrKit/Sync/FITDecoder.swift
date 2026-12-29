import Foundation

/// Reads a FIT file's messages: the header and both CRCs checked, definitions in either byte order, compressed
/// timestamp headers and developer fields skipped. Values come back raw, as the profile stores them (no scale or offset).
public enum FITDecoder {
  public enum DecodeError: Error, Equatable {
    case notFIT, truncated, badChecksum, undefinedMessage(UInt8)
  }

  public struct Message: Sendable, Hashable {
    public var global: UInt16
    public var fields: [UInt8: Value]

    /// The field's first valid integer, or nil when it's missing or holds the base type's invalid value.
    public func int(_ number: UInt8) -> Int64? {
      guard case .integers(let values) = fields[number] else { return nil }
      return values.lazy.compactMap(\.self).first
    }

    public func string(_ number: UInt8) -> String? {
      guard case .string(let text) = fields[number], !text.isEmpty else { return nil }
      return text
    }
  }

  public enum Value: Sendable, Hashable {
    /// One per element; nil where the element holds its base type's invalid value.
    case integers([Int64?])
    case string(String)
    case bytes(Data)
  }

  public static func decode(_ data: Data) throws -> [Message] {
    let bytes = [UInt8](data)
    guard bytes.count >= 12, bytes[0] == 12 || bytes[0] == 14, Array(bytes[8..<12]) == Array(".FIT".utf8) else {
      throw DecodeError.notFIT
    }
    let headerSize = Int(bytes[0])
    let dataSize = Int(UInt32(bytes[4]) | UInt32(bytes[5]) << 8 | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24)
    guard bytes.count >= headerSize + dataSize + 2 else { throw DecodeError.truncated }
    if headerSize == 14 {
      let stored = UInt16(bytes[12]) | UInt16(bytes[13]) << 8
      // A header CRC of 0 means the writer didn't compute one, which the protocol allows.
      guard stored == 0 || stored == FITEncoder.crc(Data(bytes[0..<12])) else { throw DecodeError.badChecksum }
    }
    let end = headerSize + dataSize
    let fileCRC = UInt16(bytes[end]) | UInt16(bytes[end + 1]) << 8
    guard fileCRC == FITEncoder.crc(Data(bytes[0..<end])) else { throw DecodeError.badChecksum }

    var reader = Reader(bytes: bytes, offset: headerSize, end: end)
    var definitions: [UInt8: Definition] = [:]
    var messages: [Message] = []
    while reader.offset < end {
      let header = try reader.u8()
      if header & 0x80 != 0 {
        let local = (header >> 5) & 0x03
        guard let definition = definitions[local] else { throw DecodeError.undefinedMessage(local) }
        messages.append(try reader.message(definition))
      } else if header & 0x40 != 0 {
        definitions[header & 0x0F] = try reader.definition(developer: header & 0x20 != 0)
      } else {
        let local = header & 0x0F
        guard let definition = definitions[local] else { throw DecodeError.undefinedMessage(local) }
        messages.append(try reader.message(definition))
      }
    }
    return messages
  }

  struct Definition {
    struct Field { var number: UInt8, size: Int, baseType: UInt8 }
    var global: UInt16
    var bigEndian: Bool
    var fields: [Field]
    var developerBytes: Int
  }

  struct Reader {
    let bytes: [UInt8]
    var offset: Int
    let end: Int

    mutating func u8() throws -> UInt8 {
      guard offset < end else { throw DecodeError.truncated }
      defer { offset += 1 }
      return bytes[offset]
    }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
      guard offset + count <= end else { throw DecodeError.truncated }
      defer { offset += count }
      return bytes[offset..<offset + count]
    }

    mutating func definition(developer: Bool) throws -> Definition {
      _ = try u8()
      let bigEndian = try u8() == 1
      let pair = try take(2)
      let global = bigEndian ? UInt16(pair.first!) << 8 | UInt16(pair.last!) : UInt16(pair.last!) << 8 | UInt16(pair.first!)
      let count = Int(try u8())
      var fields: [Definition.Field] = []
      for _ in 0..<count {
        let field = try take(3)
        fields.append(Definition.Field(number: field[field.startIndex], size: Int(field[field.startIndex + 1]),
                                       baseType: field[field.startIndex + 2]))
      }
      var developerBytes = 0
      if developer {
        for _ in 0..<Int(try u8()) { developerBytes += Int(try take(3).dropFirst().first!) }
      }
      return Definition(global: global, bigEndian: bigEndian, fields: fields, developerBytes: developerBytes)
    }

    mutating func message(_ definition: Definition) throws -> Message {
      var fields: [UInt8: Value] = [:]
      for field in definition.fields {
        fields[field.number] = FITDecoder.value(Array(try take(field.size)), baseType: field.baseType,
                                                bigEndian: definition.bigEndian)
      }
      _ = try take(definition.developerBytes)
      return Message(global: definition.global, fields: fields)
    }
  }

  /// An integer base type: its size in bytes, and how it marks an invalid value.
  struct IntegerType {
    enum Invalid { case allOnes, signedMax, zero }
    var size: Int
    var invalid: Invalid
  }

  static let integerTypes: [UInt8: IntegerType] = [
    0x00: IntegerType(size: 1, invalid: .allOnes), 0x02: IntegerType(size: 1, invalid: .allOnes),
    0x01: IntegerType(size: 1, invalid: .signedMax), 0x0A: IntegerType(size: 1, invalid: .zero),
    0x03: IntegerType(size: 2, invalid: .signedMax), 0x04: IntegerType(size: 2, invalid: .allOnes),
    0x0B: IntegerType(size: 2, invalid: .zero), 0x05: IntegerType(size: 4, invalid: .signedMax),
    0x06: IntegerType(size: 4, invalid: .allOnes), 0x0C: IntegerType(size: 4, invalid: .zero),
    0x0E: IntegerType(size: 8, invalid: .signedMax), 0x0F: IntegerType(size: 8, invalid: .allOnes),
    0x10: IntegerType(size: 8, invalid: .zero)
  ]

  /// Decodes one field by its base type: integers element by element, strings up to their first null; floats and
  /// bytes stay raw.
  static func value(_ raw: [UInt8], baseType: UInt8, bigEndian: Bool) -> Value {
    let type = baseType & 0x1F
    if type == 0x07 { return .string(String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8) ?? "") }
    guard let integer = integerTypes[type], raw.count >= integer.size else { return .bytes(Data(raw)) }
    let bits = integer.size * 8
    let allOnes = bits == 64 ? UInt64.max : (UInt64(1) << UInt64(bits)) - 1
    let values = stride(from: 0, to: raw.count - integer.size + 1, by: integer.size).map { start -> Int64? in
      let element = raw[start..<start + integer.size]
      let unsigned = (bigEndian ? Array(element) : element.reversed()).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
      switch integer.invalid {
      case .zero: return unsigned == 0 ? nil : Int64(truncatingIfNeeded: unsigned)
      case .allOnes: return unsigned == allOnes ? nil : Int64(truncatingIfNeeded: unsigned)
      case .signedMax: return unsigned == allOnes >> 1 ? nil : Int64(bitPattern: unsigned << UInt64(64 - bits)) >> (64 - bits)
      }
    }
    return .integers(values)
  }
}
