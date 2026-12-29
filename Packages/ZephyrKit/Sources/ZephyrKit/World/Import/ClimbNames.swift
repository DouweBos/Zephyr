import Foundation

/// Names for an imported route and its climbs from the map round them, as the classics name theirs: a climb after
/// the peak or pass at its top ("Côte d'Ereffe"), else the place it climbs to ("Côte de Bellaire"); a route after the
/// town it starts from ("Huy loop").
nonisolated public enum ClimbNames {
  /// A peak or pass this close to a climb's top names it; else a place this close.
  public static let peakM = 600.0, placeM = 2500.0
  /// Named when no place is near the start of a route drawn without a name.
  public static let unnamed = "Drawn route"

  /// A named place or summit on the map, in the island's metres.
  public struct Feature: Sendable {
    public let name: String, x: Double, y: Double

    public init(name: String, x: Double, y: Double) {
      self.name = name
      self.x = x
      self.y = y
    }
  }

  /// The route's start town, a loop's with "loop" after it.
  public static func route(startingFrom place: String?, isLoop: Bool) -> String {
    guard let place else { return unnamed }
    return isLoop ? "\(place) loop" : place
  }

  /// Each climb's name from its top, or nil where nothing on the map is near; a name already taken gets a number.
  /// A place names it in the route's local language ("Côte de Bellaire", "Kemmelberg", "Salita di Arco").
  public static func climbs(tops: [(x: Double, y: Double)], peaks: [Feature], places: [Feature],
                            language: Language = .french) -> [String?] {
    var taken: [String: Int] = [:]
    return tops.map { top in
      guard let name = climb(top: top, peaks: peaks, places: places, language: language) else { return nil }
      taken[name, default: 0] += 1
      return taken[name]! == 1 ? name : "\(name) \(taken[name]!)"
    }
  }

  static func climb(top: (x: Double, y: Double), peaks: [Feature], places: [Feature], language: Language) -> String? {
    func nearest(_ features: [Feature], within m: Double) -> Feature? {
      features.map { ($0, hypot($0.x - top.x, $0.y - top.y)) }.filter { $0.1 <= m }.min { $0.1 < $1.1 }?.0
    }
    if let peak = nearest(peaks, within: peakM) { return peak.name }
    return nearest(places, within: placeM).map { language.climb(to: $0.name) }
  }

  /// "Côte de Bellaire", the French article folded in: "Côte d'Ahin", "Côte du Tilleul", "Côte des Forges".
  public static func côte(_ place: String) -> String {
    Language.french.climb(to: place)
  }
}
