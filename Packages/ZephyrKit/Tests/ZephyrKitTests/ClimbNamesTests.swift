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
}
