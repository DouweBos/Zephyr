import Foundation

/// JSON that keeps its key order and, for every value nobody edited, its original text: the island editor saves
/// `aeolia.json` with diffs only where it changed. Also the editor's general JSON for CLI and MCP arguments.
nonisolated public struct DesignJSON: Sendable, Equatable, CustomStringConvertible {
  public indirect enum Value: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([DesignJSON])
    case object([Member])
  }

  public struct Member: Sendable, Equatable {
    public var key: String
    public var value: DesignJSON
    public init(_ key: String, _ value: DesignJSON) {
      self.key = key
      self.value = value
    }
  }

  public var value: Value
  /// The source text, until this value or anything inside it is edited.
  var raw: String?

  public init(_ value: Value) { self.value = value }

  public static func == (a: DesignJSON, b: DesignJSON) -> Bool { a.value == b.value }

  public static let null = DesignJSON(.null)
  public static func number(_ v: Double) -> DesignJSON { DesignJSON(.number(v)) }
  public static func string(_ v: String) -> DesignJSON { DesignJSON(.string(v)) }
  public static func bool(_ v: Bool) -> DesignJSON { DesignJSON(.bool(v)) }
  public static func array(_ v: [DesignJSON]) -> DesignJSON { DesignJSON(.array(v)) }
  public static func object(_ pairs: [(String, DesignJSON)]) -> DesignJSON { DesignJSON(.object(pairs.map { Member($0.0, $0.1) })) }
  public static func numbers(_ v: [Double]) -> DesignJSON { .array(v.map { .number($0) }) }

  // MARK: Reading

  public var string: String? { if case let .string(s) = value { s } else { nil } }
  public var number: Double? { if case let .number(n) = value { n } else { nil } }
  public var bool: Bool? { if case let .bool(b) = value { b } else { nil } }
  public var array: [DesignJSON]? { if case let .array(a) = value { a } else { nil } }
  public var members: [Member]? { if case let .object(m) = value { m } else { nil } }
  public var isNull: Bool { value == .null }
  public var numbers: [Double]? { array?.compactMap(\.number) }

  public subscript(key: String) -> DesignJSON? {
    get { members?.first { $0.key == key }?.value }
    set {
      guard case var .object(members) = value else { return }
      if let i = members.firstIndex(where: { $0.key == key }) {
        if let newValue { members[i].value = newValue } else { members.remove(at: i) }
      } else if let newValue {
        members.append(Member(key, newValue))
      }
      value = .object(members)
      raw = nil
    }
  }

  public var description: String { format() }

  // MARK: Parsing

  public struct ParseError: Error, CustomStringConvertible {
    public let offset: Int
    public let reason: String
    public var description: String { "JSON error at byte \(offset): \(reason)" }
  }

  public init(parsing text: String) throws {
    var parser = Parser(bytes: Array(text.utf8))
    parser.skipSpace()
    self = try parser.value()
    parser.skipSpace()
    guard parser.at == parser.bytes.count else { throw ParseError(offset: parser.at, reason: "trailing text") }
  }

  private struct Parser {
    let bytes: [UInt8]
    var at = 0

    mutating func skipSpace() {
      while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
    }

    func fail(_ reason: String) -> ParseError { ParseError(offset: at, reason: reason) }

    mutating func value() throws -> DesignJSON {
      guard at < bytes.count else { throw fail("unexpected end") }
      let start = at
      var node: DesignJSON
      switch bytes[at] {
      case UInt8(ascii: "{"): node = DesignJSON(.object(try members()))
      case UInt8(ascii: "["): node = DesignJSON(.array(try items()))
      case UInt8(ascii: "\""): node = DesignJSON(.string(try string()))
      case UInt8(ascii: "t"): try literal("true"); node = .bool(true)
      case UInt8(ascii: "f"): try literal("false"); node = .bool(false)
      case UInt8(ascii: "n"): try literal("null"); node = .null
      default: node = .number(try number())
      }
      node.raw = String(decoding: bytes[start..<at], as: UTF8.self)
      return node
    }

    mutating func literal(_ word: String) throws {
      let w = Array(word.utf8)
      guard at + w.count <= bytes.count, Array(bytes[at..<(at + w.count)]) == w else { throw fail("expected \(word)") }
      at += w.count
    }

    mutating func number() throws -> Double {
      let start = at
      while at < bytes.count, "+-0123456789.eE".utf8.contains(bytes[at]) { at += 1 }
      guard let v = Double(String(decoding: bytes[start..<at], as: UTF8.self)) else { throw fail("bad number") }
      return v
    }

    mutating func string() throws -> String {
      at += 1
      var out: [UInt8] = []
      while at < bytes.count {
        let b = bytes[at]
        at += 1
        if b == UInt8(ascii: "\"") { return String(decoding: out, as: UTF8.self) }
        guard b == UInt8(ascii: "\\") else { out.append(b); continue }
        guard at < bytes.count else { break }
        let e = bytes[at]
        at += 1
        switch e {
        case UInt8(ascii: "n"): out.append(0x0A)
        case UInt8(ascii: "t"): out.append(0x09)
        case UInt8(ascii: "r"): out.append(0x0D)
        case UInt8(ascii: "b"): out.append(0x08)
        case UInt8(ascii: "f"): out.append(0x0C)
        case UInt8(ascii: "u"):
          guard at + 4 <= bytes.count, var code = UInt32(String(decoding: bytes[at..<(at + 4)], as: UTF8.self), radix: 16) else {
            throw fail("bad escape")
          }
          at += 4
          // A surrogate pair spells one character in two escapes.
          if (0xD800..<0xDC00).contains(code), at + 6 <= bytes.count, bytes[at] == UInt8(ascii: "\\"),
             let low = UInt32(String(decoding: bytes[(at + 2)..<(at + 6)], as: UTF8.self), radix: 16) {
            code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
            at += 6
          }
          out += Array(String(Character(Unicode.Scalar(code) ?? "?")).utf8)
        default: out.append(e)
        }
      }
      throw fail("unterminated string")
    }

    mutating func items() throws -> [DesignJSON] {
      at += 1
      var out: [DesignJSON] = []
      skipSpace()
      if at < bytes.count, bytes[at] == UInt8(ascii: "]") { at += 1; return out }
      while true {
        skipSpace()
        out.append(try value())
        skipSpace()
        guard at < bytes.count else { throw fail("unterminated array") }
        if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
        if bytes[at] == UInt8(ascii: "]") { at += 1; return out }
        throw fail("expected , or ]")
      }
    }

    mutating func members() throws -> [Member] {
      at += 1
      var out: [Member] = []
      skipSpace()
      if at < bytes.count, bytes[at] == UInt8(ascii: "}") { at += 1; return out }
      while true {
        skipSpace()
        guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { throw fail("expected a key") }
        let key = try string()
        skipSpace()
        guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { throw fail("expected :") }
        at += 1
        skipSpace()
        out.append(Member(key, try value()))
        skipSpace()
        guard at < bytes.count else { throw fail("unterminated object") }
        if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
        if bytes[at] == UInt8(ascii: "}") { at += 1; return out }
        throw fail("expected , or }")
      }
    }
  }
}

// MARK: - Writing

nonisolated extension DesignJSON {
  /// Lines stay within this many columns where they can, as `aeolia.json` is laid out by hand.
  public static let width = 120

  /// The value as text: unedited values as they were written, edited ones laid out like the rest of the file
  /// (short arrays and objects on one line, point lists wrapped, longer objects a member a line).
  public func format(indent: Int = 0, column: Int = 0, keepRaw: Bool = true) -> String {
    if keepRaw, let raw { return raw }
    switch value {
    case .null: return "null"
    case let .bool(b): return b ? "true" : "false"
    case let .number(n): return Self.format(number: n)
    case let .string(s): return Self.quote(s)
    case let .array(items):
      if items.isEmpty { return "[]" }
      let inline = items.map { $0.format(indent: indent, column: 0, keepRaw: keepRaw) }
      let flat = "[" + inline.joined(separator: ", ") + "]"
      if !flat.contains("\n"), column + flat.count <= Self.width { return flat }
      let pad = String(repeating: " ", count: indent + 2)
      if items.allSatisfy({ $0.isScalar || $0.isScalarArray }), !inline.contains(where: { $0.contains("\n") }) {
        // Point lists fill each line.
        var lines: [String] = [], line = ""
        for (k, text) in inline.enumerated() {
          let piece = text + (k < inline.count - 1 ? "," : "")
          if !line.isEmpty, pad.count + line.count + 1 + piece.count > Self.width {
            lines.append(line)
            line = piece
          } else {
            line += (line.isEmpty ? "" : " ") + piece
          }
        }
        lines.append(line)
        return "[\n" + lines.map { pad + $0 }.joined(separator: "\n") + "\n" + String(repeating: " ", count: indent) + "]"
      }
      let body = items.map { pad + $0.format(indent: indent + 2, column: pad.count, keepRaw: keepRaw) }
      return "[\n" + body.joined(separator: ",\n") + "\n" + String(repeating: " ", count: indent) + "]"
    case let .object(members):
      if members.isEmpty { return "{}" }
      let flat = "{" + members.map { Self.quote($0.key) + ": " + $0.value.format(indent: indent, column: 0, keepRaw: keepRaw) }
        .joined(separator: ", ") + "}"
      if !flat.contains("\n"), column + flat.count <= Self.width, members.allSatisfy({ $0.value.isScalar || $0.value.isScalarArray }) {
        return flat
      }
      let pad = String(repeating: " ", count: indent + 2)
      let body = members.map { m -> String in
        let head = pad + Self.quote(m.key) + ": "
        return head + m.value.format(indent: indent + 2, column: head.count, keepRaw: keepRaw)
      }
      return "{\n" + body.joined(separator: ",\n") + "\n" + String(repeating: " ", count: indent) + "}"
    }
  }

  /// The whole document as a file, with a trailing newline.
  public func fileText() -> String { format() + "\n" }

  /// Compact single-line JSON, for CLI and MCP output.
  public var compact: String {
    switch value {
    case let .array(items): "[" + items.map(\.compact).joined(separator: ",") + "]"
    case let .object(members): "{" + members.map { Self.quote($0.key) + ":" + $0.value.compact }.joined(separator: ",") + "}"
    default: format(keepRaw: false)
    }
  }

  /// Readable JSON laid out afresh, for CLI output.
  public var pretty: String { format(keepRaw: false) }

  var isScalar: Bool {
    switch value {
    case .array, .object: false
    default: true
    }
  }

  var isScalarArray: Bool { array?.allSatisfy(\.isScalar) ?? false }

  /// Whole numbers without a decimal point; others to 0.1 mm in kilometres, as short as they go.
  static func format(number n: Double) -> String {
    guard n.isFinite else { return "null" }
    let rounded = (n * 10_000).rounded() / 10_000
    if rounded == rounded.rounded(), abs(rounded) < 1e15 { return String(Int64(rounded)) }
    return "\(rounded)"
  }

  static func quote(_ s: String) -> String {
    var out = "\""
    for scalar in s.unicodeScalars {
      switch scalar {
      case "\"": out += "\\\""
      case "\\": out += "\\\\"
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      default:
        if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
      }
    }
    return out + "\""
  }
}

// MARK: - Editing in place

nonisolated extension DesignJSON {
  public enum Step: Sendable, Equatable {
    case key(String)
    case index(Int)
  }

  public struct PathError: Error, CustomStringConvertible {
    public let path: String
    public var description: String { "nothing at \(path)" }
  }

  /// Changes the value at `path`, forgetting the source text of it and everything round it so they're written afresh;
  /// what's inside it keeps its own.
  public mutating func modify<T>(_ path: [Step], _ body: (inout DesignJSON) throws -> T) throws -> T {
    guard let step = path.first else {
      let out = try body(&self)
      raw = nil
      return out
    }
    let rest = Array(path.dropFirst())
    switch (step, value) {
    case let (.key(key), .object(members)):
      var members = members
      guard let i = members.firstIndex(where: { $0.key == key }) else { throw PathError(path: key) }
      let out = try members[i].value.modify(rest, body)
      value = .object(members)
      raw = nil
      return out
    case let (.index(i), .array(items)):
      var items = items
      guard items.indices.contains(i) else { throw PathError(path: "[\(i)]") }
      let out = try items[i].modify(rest, body)
      value = .array(items)
      raw = nil
      return out
    default:
      throw PathError(path: "\(step)")
    }
  }

  public func at(_ path: [Step]) -> DesignJSON? {
    var node = self
    for step in path {
      switch step {
      case let .key(k):
        guard let next = node[k] else { return nil }
        node = next
      case let .index(i):
        guard let a = node.array, a.indices.contains(i) else { return nil }
        node = a[i]
      }
    }
    return node
  }
}
