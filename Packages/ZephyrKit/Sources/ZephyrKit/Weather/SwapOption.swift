import Foundation

/// A one-tap alternative for an outdoor session the weather rules out, as the backend offers it (`{kind, …}`).
public enum SwapOption: Codable, Hashable, Sendable, Identifiable {
  /// The same session on the trainer, in ERG.
  case indoor
  /// A strength session with about the same training load.
  case strength(templateID: String, tss: Double)
  /// Trade places with a drier day later this week.
  case move(to: Date, verdict: WeatherVerdict)

  public var id: String {
    switch self {
    case .indoor: "indoor"
    case .strength(let id, _): "strength-\(id)"
    case .move(let date, _): "move-\(ISO8601.day(date))"
    }
  }

  public var kind: SwapKind {
    switch self {
    case .indoor: .indoor
    case .strength: .strength
    case .move: .move
    }
  }

  private enum CodingKeys: String, CodingKey { case kind, templateID, tss, to, verdict }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    switch try c.decode(String.self, forKey: .kind) {
    case "strength": self = .strength(templateID: try c.decode(String.self, forKey: .templateID), tss: try c.decode(Double.self, forKey: .tss))
    case "move": self = .move(to: try c.decode(Date.self, forKey: .to), verdict: try c.decode(WeatherVerdict.self, forKey: .verdict))
    default: self = .indoor
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .indoor: try c.encode("indoor", forKey: .kind)
    case .strength(let id, let tss): try c.encode("strength", forKey: .kind); try c.encode(id, forKey: .templateID); try c.encode(tss, forKey: .tss)
    case .move(let to, let verdict): try c.encode("move", forKey: .kind); try c.encode(to, forKey: .to); try c.encode(verdict, forKey: .verdict)
    }
  }
}
