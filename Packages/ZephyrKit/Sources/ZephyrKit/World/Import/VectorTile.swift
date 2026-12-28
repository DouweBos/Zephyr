import Foundation

/// A Mapbox Vector Tile (protobuf) as OpenFreeMap serves it in the OpenMapTiles schema: its layers' features with
/// their tags and geometry, in the tile's own grid (0...extent, y down).
nonisolated public struct VectorTile: Sendable {
  public enum Value: Hashable, Sendable {
    case string(String), number(Double), bool(Bool)

    public var string: String? { if case .string(let s) = self { s } else { nil } }
  }

  public enum Kind: Int, Sendable { case unknown = 0, point, line, polygon }

  public struct Feature: Sendable {
    public let kind: Kind
    public let tags: [String: Value]
    /// Lines for a line, rings for a polygon (exterior and holes together, filled even-odd), one-point runs for points.
    public let geometry: [[(x: Double, y: Double)]]

    public func string(_ key: String) -> String? { tags[key]?.string }
  }

  public struct Layer: Sendable {
    public let name: String
    public let extent: Double
    public let features: [Feature]
  }

  public let layers: [String: Layer]

  /// Decodes a tile, gzipped or not, keeping only the named layers (all when nil).
  public init(_ data: Data, layers wanted: Set<String>? = nil) throws {
    let bytes = [UInt8](try Inflate.gunzipIfNeeded(data))
    var reader = Protobuf(bytes[...])
    var out: [String: Layer] = [:]
    while let (field, wire) = try reader.key() {
      guard field == 3, wire == 2 else { try reader.skip(wire); continue }
      let layer = try Self.layer(Protobuf(try reader.bytes()), wanted: wanted)
      if let layer { out[layer.name] = layer }
    }
    layers = out
  }

  public subscript(_ name: String) -> Layer? { layers[name] }

  private static func layer(_ r: Protobuf, wanted: Set<String>?) throws -> Layer? {
    var r = r, name = "", extent = 4096.0
    var keys: [String] = [], values: [Value] = [], raw: [ArraySlice<UInt8>] = []
    while let (field, wire) = try r.key() {
      switch (field, wire) {
      case (1, 2): name = String(decoding: try r.bytes(), as: UTF8.self)
      case (2, 2): raw.append(try r.bytes())
      case (3, 2): keys.append(String(decoding: try r.bytes(), as: UTF8.self))
      case (4, 2): values.append(try value(Protobuf(try r.bytes())))
      case (5, 0): extent = Double(try r.varint())
      default: try r.skip(wire)
      }
    }
    if let wanted, !wanted.contains(name) { return nil }
    let features = try raw.map { try feature(Protobuf($0), keys: keys, values: values) }
    return Layer(name: name, extent: extent, features: features)
  }

  private static func value(_ r: Protobuf) throws -> Value {
    var r = r, v = Value.string("")
    while let (field, wire) = try r.key() {
      switch (field, wire) {
      case (1, 2): v = .string(String(decoding: try r.bytes(), as: UTF8.self))
      case (2, 5): v = .number(Double(Float(bitPattern: try r.fixed32())))
      case (3, 1): v = .number(Double(bitPattern: try r.fixed64()))
      case (4, 0): v = .number(Double(Int64(bitPattern: try r.varint())))
      case (5, 0): v = .number(Double(try r.varint()))
      case (6, 0): v = .number(Double(Protobuf.zigzag(try r.varint())))
      case (7, 0): v = .bool(try r.varint() != 0)
      default: try r.skip(wire)
      }
    }
    return v
  }

  private static func feature(_ r: Protobuf, keys: [String], values: [Value]) throws -> Feature {
    var r = r, kind = Kind.unknown, tags: [String: Value] = [:], commands: [UInt32] = []
    while let (field, wire) = try r.key() {
      switch (field, wire) {
      case (2, 2):
        let packed = try r.packed()
        for i in stride(from: 0, to: packed.count - 1, by: 2) {
          let k = Int(packed[i]), v = Int(packed[i + 1])
          if k < keys.count, v < values.count { tags[keys[k]] = values[v] }
        }
      case (3, 0): kind = Kind(rawValue: Int(try r.varint())) ?? .unknown
      case (4, 2): commands = try r.packed()
      default: try r.skip(wire)
      }
    }
    return Feature(kind: kind, tags: tags, geometry: geometry(commands))
  }

  /// MoveTo, LineTo and ClosePath commands with zigzag deltas, into runs of points.
  static func geometry(_ commands: [UInt32]) -> [[(x: Double, y: Double)]] {
    var runs: [[(x: Double, y: Double)]] = [], run: [(x: Double, y: Double)] = []
    var x: Int64 = 0, y: Int64 = 0, i = 0
    while i < commands.count {
      let id = commands[i] & 7, count = Int(commands[i] >> 3)
      i += 1
      switch id {
      case 1, 2:
        for _ in 0..<count where i + 1 < commands.count {
          if id == 1, !run.isEmpty { runs.append(run); run = [] }
          x += Protobuf.zigzag(UInt64(commands[i]))
          y += Protobuf.zigzag(UInt64(commands[i + 1]))
          run.append((Double(x), Double(y)))
          i += 2
        }
      case 7:
        if let first = run.first { run.append(first) }
      default:
        i = commands.count
      }
    }
    if !run.isEmpty { runs.append(run) }
    return runs
  }
}

/// Just enough protobuf to read vector tiles.
nonisolated struct Protobuf {
  enum Failure: Error { case truncated }
  private var data: ArraySlice<UInt8>

  init(_ data: ArraySlice<UInt8>) { self.data = data }

  mutating func key() throws -> (field: Int, wire: Int)? {
    guard !data.isEmpty else { return nil }
    let k = try varint()
    return (Int(k >> 3), Int(k & 7))
  }

  mutating func varint() throws -> UInt64 {
    var result: UInt64 = 0, shift: UInt64 = 0
    while let b = data.popFirst() {
      result |= UInt64(b & 0x7F) << shift
      if b < 0x80 { return result }
      shift += 7
      if shift > 63 { break }
    }
    throw Failure.truncated
  }

  mutating func bytes() throws -> ArraySlice<UInt8> {
    let n = Int(try varint())
    guard n <= data.count else { throw Failure.truncated }
    defer { data = data.dropFirst(n) }
    return data.prefix(n)
  }

  mutating func fixed32() throws -> UInt32 {
    guard data.count >= 4 else { throw Failure.truncated }
    defer { data = data.dropFirst(4) }
    return data.prefix(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
  }

  mutating func fixed64() throws -> UInt64 {
    guard data.count >= 8 else { throw Failure.truncated }
    defer { data = data.dropFirst(8) }
    return data.prefix(8).reversed().reduce(0) { $0 << 8 | UInt64($1) }
  }

  mutating func packed() throws -> [UInt32] {
    var inner = Protobuf(try bytes()), out: [UInt32] = []
    while !inner.data.isEmpty { out.append(UInt32(truncatingIfNeeded: try inner.varint())) }
    return out
  }

  mutating func skip(_ wire: Int) throws {
    switch wire {
    case 0: _ = try varint()
    case 1: _ = try fixed64()
    case 2: _ = try bytes()
    case 5: _ = try fixed32()
    default: throw Failure.truncated
    }
  }

  static func zigzag(_ v: UInt64) -> Int64 { Int64(bitPattern: v >> 1) ^ -Int64(bitPattern: v & 1) }
}
