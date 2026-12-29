import Testing
@testable import ZephyrKit

/// Imported routes and their climbs named from the map, as the classics are named.
struct ClimbNamesTests {
  @Test func aClimbIsNamedAfterThePeakAtItsTopElseThePlaceItClimbsTo() {
    let peaks = [ClimbNames.Feature(name: "Côte d'Ereffe", x: 0, y: 500)]
    let places = [ClimbNames.Feature(name: "Bellaire", x: 100, y: 0), ClimbNames.Feature(name: "Ahin", x: 5000, y: 0)]
    let tops: [(x: Double, y: Double)] = [(0, 0), (3000, 0), (3100, 0), (20000, 0)]
    // A peak within 600 m first, else the nearest place within 2.5 km; one already taken is numbered; none far off.
    #expect(ClimbNames.climbs(tops: tops, peaks: peaks, places: places) == ["Côte d'Ereffe", "Côte d'Ahin", "Côte d'Ahin 2", nil])
    #expect(ClimbNames.climbs(tops: [(100, -700)], peaks: peaks, places: places) == ["Côte de Bellaire"])
  }

  @Test func theFrenchArticleFoldsIntoThePlacesName() {
    #expect(ClimbNames.côte("Bellaire") == "Côte de Bellaire")
    #expect(ClimbNames.côte("Ahin") == "Côte d'Ahin")
    #expect(ClimbNames.côte("Le Tilleul") == "Côte du Tilleul")
    #expect(ClimbNames.côte("La Sarte") == "Côte de la Sarte")
    #expect(ClimbNames.côte("Les Forges") == "Côte des Forges")
  }

  @Test func aRouteIsNamedAfterTheTownItStartsFrom() {
    #expect(ClimbNames.route(startingFrom: "Huy", isLoop: true) == "Huy loop")
    #expect(ClimbNames.route(startingFrom: "Huy", isLoop: false) == "Huy")
    #expect(ClimbNames.route(startingFrom: nil, isLoop: true) == ClimbNames.unnamed)
  }

  @Test func climbsAreNamedInTheLocalLanguage() {
    typealias Lang = ClimbNames.Language
    // Where the route starts picks the language, the classics' regions on either side of their borders.
    let starts: [Lang: [String: (lat: Double, lon: Double)]] = [
      .french: [
        "Huy": (50.52, 5.24), "Mouscron": (50.74, 3.21), "Brussels": (50.85, 4.35), "Wiltz": (49.97, 5.93), "Alpe d'Huez": (45.09, 6.07),
        "Lausanne": (46.52, 6.63), "Strasbourg": (48.58, 7.75), "Montréal": (45.50, -73.57)
      ],
      .dutch: ["Kemmel": (50.78, 2.83), "Geraardsbergen": (50.77, 3.88), "Valkenburg": (50.86, 5.83)],
      .german: [
        "Zürich": (47.37, 8.54), "Bolzano": (46.60, 11.35), "Prad am Stilfserjoch": (46.62, 10.59), "Kitzbühel": (47.45, 12.39),
        "Feldberg": (47.87, 8.00)
      ],
      .italian: ["Lugano": (46.00, 8.95), "Sanremo": (43.82, 7.78)],
      .spanish: ["Angliru": (43.22, -5.94), "Teide": (28.27, -16.64)],
      .catalan: ["Montserrat": (41.60, 1.83), "Sóller": (39.77, 2.71)],
      .portuguese: ["Senhora da Graça": (41.42, -7.91)],
      .english: ["Box Hill": (51.25, -0.32)]
    ]
    for (language, places) in starts {
      for (place, start) in places { #expect(Lang.at(lat: start.lat, lon: start.lon) == language, "\(place)") }
    }
    #expect(Lang.dutch.climb(to: "Kemmel") == "Kemmelberg")
    #expect(Lang.dutch.climb(to: "Kluisberg") == "Kluisberg")
    #expect(Lang.italian.climb(to: "Il Poggio") == "Salita del Poggio")
    #expect(Lang.italian.climb(to: "Arco") == "Salita di Arco")
    #expect(Lang.spanish.climb(to: "La Cruz") == "Alto de la Cruz")
    #expect(Lang.catalan.climb(to: "La Rabassa") == "Alt de la Rabassa")
    #expect(Lang.german.climb(to: "Kirchberg") == "Anstieg nach Kirchberg")
    #expect(Lang.english.climb(to: "Box") == "Box Hill")
    #expect(Lang.portuguese.climb(to: "Graça") == "Subida a Graça")
    let places = [ClimbNames.Feature(name: "Kemmel", x: 0, y: 0)]
    #expect(ClimbNames.climbs(tops: [(0, 100)], peaks: [], places: places, language: .dutch) == ["Kemmelberg"])
  }
}
