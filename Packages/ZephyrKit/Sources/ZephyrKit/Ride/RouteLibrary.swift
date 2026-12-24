import Foundation

/// Zephyr Ride's routes. Each is generated on the device from its seed, so the big screen works offline.
public enum RouteLibrary {
  public static let all: [Route] = [
    Route(id: "polder-lap", name: "Polder Lap", style: .flats, lengthKm: 18, seed: 11),
    Route(id: "dyke-road", name: "Dyke Road", style: .flats, lengthKm: 34, seed: 12),
    Route(id: "windmill-run", name: "Windmill Run", style: .flats, lengthKm: 62, seed: 13),
    Route(id: "saltmarsh", name: "Saltmarsh", style: .coast, lengthKm: 22, seed: 21),
    Route(id: "cliff-top", name: "Cliff Top", style: .coast, lengthKm: 41, seed: 22),
    Route(id: "lighthouse-loop", name: "Lighthouse Loop", style: .coast, lengthKm: 75, seed: 23),
    Route(id: "beech-woods", name: "Beech Woods", style: .hills, lengthKm: 25, seed: 31),
    Route(id: "three-ridges", name: "Three Ridges", style: .hills, lengthKm: 48, seed: 32),
    Route(id: "valley-circuit", name: "Valley Circuit", style: .hills, lengthKm: 90, seed: 33),
    Route(id: "col-du-vent", name: "Col du Vent", style: .alpine, lengthKm: 30, seed: 41),
    Route(id: "glacier-road", name: "Glacier Road", style: .alpine, lengthKm: 56, seed: 42),
    Route(id: "high-passes", name: "High Passes", style: .alpine, lengthKm: 88, seed: 43),
  ]

  public static func route(id: String) -> Route? { all.first { $0.id == id } }
}
