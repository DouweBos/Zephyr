import Foundation

nonisolated extension ClimbNames {
  /// The language a climb is named in where the place at its top names it, as the region's own climbs are named.
  public enum Language: String, Sendable, CaseIterable {
    case french = "fr", dutch = "nl", italian = "it", spanish = "es", catalan = "ca", german = "de", english = "en"
    case portuguese = "pt"

    /// "Côte de Bellaire", "Kemmelberg", "Salita del Poggio", "Alto de la Cruz", "Alt de la Rabassa",
    /// "Anstieg nach Kirchberg", "Box Hill", "Subida a Graça".
    public func climb(to place: String) -> String {
      switch self {
      case .french:
        let vowels = Set("AEIOUYÂÉÈÊÎÔÛaeiouy")
        return Self.fold(place, articles: [("Le ", "du "), ("La ", "de la "), ("Les ", "des "), ("L'", "de l'"), ("L’", "de l’")],
                         prefix: "Côte ", plain: place.first.map { vowels.contains($0) } == true ? "d'" : "de ")
      case .dutch:
        let lower = place.lowercased()
        return ["berg", "bergen", "berge"].contains { lower.hasSuffix($0) } ? place : place + "berg"
      case .italian:
        return Self.fold(place, articles: [("Il ", "del "), ("Lo ", "dello "), ("La ", "della "), ("L'", "dell'"), ("L’", "dell’"),
                                           ("I ", "dei "), ("Gli ", "degli "), ("Le ", "delle ")], prefix: "Salita ", plain: "di ")
      case .spanish:
        return Self.fold(place, articles: [("El ", "del "), ("La ", "de la "), ("Los ", "de los "), ("Las ", "de las ")],
                         prefix: "Alto ", plain: "de ")
      case .catalan:
        let articles = [("El ", "del "), ("La ", "de la "), ("Els ", "dels "), ("Les ", "de les "), ("L'", "de l'"), ("L’", "de l’")]
        return Self.fold(place, articles: articles, prefix: "Alt ", plain: "de ")
      case .german: return "Anstieg nach \(place)"
      case .english: return "\(place) Hill"
      case .portuguese:
        return Self.fold(place, articles: [("O ", "ao "), ("A ", "à "), ("Os ", "aos "), ("As ", "às ")], prefix: "Subida ", plain: "a ")
      }
    }

    static func fold(_ place: String, articles: [(String, String)], prefix: String, plain: String) -> String {
      for (article, folded) in articles where place.hasPrefix(article) {
        return prefix + folded + place.dropFirst(article.count)
      }
      return prefix + plain + place
    }

    /// The language spoken where a route starts, from `regions`, drawn coarsely (to within about 10 km),
    /// French where none is drawn, as the côte the classics use.
    public static func at(lat: Double, lon: Double) -> Language {
      regions.first { $0.contains(lat: lat, lon: lon) }?.language ?? .french
    }
  }
}
