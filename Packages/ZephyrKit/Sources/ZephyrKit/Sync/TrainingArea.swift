import Foundation

/// Where the rider trains, for weather swaps: the profile's `trainingArea`, never their door.
public struct TrainingArea: Codable, Hashable, Sendable {
  public var latitude: Double
  public var longitude: Double
  public var name: String?

  /// Rounded to 0.1° (about 11 km) before it leaves the device; the backend rounds it again.
  public init(latitude: Double, longitude: Double, name: String? = nil) {
    self.latitude = (latitude * 10).rounded() / 10
    self.longitude = (longitude * 10).rounded() / 10
    self.name = name
  }
}

/// A place the backend found by name (`GET /api/places`).
public struct PlaceMatch: Codable, Hashable, Sendable, Identifiable {
  public var name: String
  public var region: String?
  public var country: String?
  public var latitude: Double
  public var longitude: Double

  public var id: String { "\(name)|\(latitude)|\(longitude)" }
  /// "Utrecht, Utrecht, Netherlands" without repeats.
  public var line: String {
    var parts: [String] = []
    for part in [name, region, country].compactMap({ $0 }) where !part.isEmpty && !parts.contains(part) { parts.append(part) }
    return parts.joined(separator: ", ")
  }
  public var area: TrainingArea { TrainingArea(latitude: latitude, longitude: longitude, name: name) }
}
