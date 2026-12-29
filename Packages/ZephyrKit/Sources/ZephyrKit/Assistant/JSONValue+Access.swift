import Foundation

/// Reading and writing untyped JSON for MCP messages, tool arguments and the Claude CLI's stream, where the shape
/// depends on the tool.
nonisolated extension JSONValue {
  public subscript(key: String) -> JSONValue? {
    if case .object(let object) = self { return object[key] }
    return nil
  }

  public var stringValue: String? {
    if case .string(let value) = self { return value }
    return nil
  }

  public var doubleValue: Double? {
    switch self {
    case .number(let value): value
    case .string(let value): Double(value)
    default: nil
    }
  }

  public var intValue: Int? { doubleValue.map { Int($0) } }

  public var boolValue: Bool? {
    switch self {
    case .bool(let value): value
    case .string(let value): ["true", "1", "yes"].contains(value.lowercased())
    default: nil
    }
  }

  public var arrayValue: [JSONValue]? {
    if case .array(let value) = self { return value }
    return nil
  }

  public var objectValue: [String: JSONValue]? {
    if case .object(let value) = self { return value }
    return nil
  }

  /// Strings from an array, or a lone string as a one-element list: models send either.
  public var stringList: [String]? {
    switch self {
    case .array(let values): values.compactMap(\.stringValue)
    case .string(let value): [value]
    default: nil
    }
  }

  public static func parse(_ data: Data) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: data)
  }

  public static func parse(_ text: String) throws -> JSONValue {
    try parse(Data(text.utf8))
  }

  /// Sorted keys, so fixtures and tests compare stable text; whole numbers without a fraction.
  public func encoded(pretty: Bool = false) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(Self.integral(self)) else { return "null" }
    return String(decoding: data, as: UTF8.self)
  }

  private enum Integral: Encodable {
    case value(JSONValue)
    func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      guard case .value(let value) = self else { return }
      switch value {
      case .number(let number) where number.rounded() == number && abs(number) < 1e15: try container.encode(Int64(number))
      case .array(let items): try container.encode(items.map(Integral.value))
      case .object(let object): try container.encode(object.mapValues(Integral.value))
      default: try container.encode(value)
      }
    }
  }

  private static func integral(_ value: JSONValue) -> Integral { .value(value) }
}

nonisolated extension JSONValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
  ExpressibleByFloatLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
  public init(stringLiteral value: String) { self = .string(value) }
  public init(booleanLiteral value: Bool) { self = .bool(value) }
  public init(integerLiteral value: Int) { self = .number(Double(value)) }
  public init(floatLiteral value: Double) { self = .number(value) }
  public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
  public init(dictionaryLiteral elements: (String, JSONValue)...) {
    self = .object(Dictionary(elements, uniquingKeysWith: { $1 }))
  }
  public init(nilLiteral: ()) { self = .null }
}
