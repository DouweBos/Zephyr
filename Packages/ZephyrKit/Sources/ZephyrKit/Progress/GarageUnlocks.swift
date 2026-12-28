import Foundation

/// A Garage choice that levels unlock. Body, skin and hair are who the rider is, so they're never locked.
nonisolated public enum GarageItem: Codable, Hashable, Sendable {
  case paint(RiderLook.Paint)
  case design(RiderLook.KitDesign)
  case sponsor(RiderLook.Sponsor)
  case lens(RiderLook.Lens)
  case rims(RiderLook.Rims)
  case tanWalls

  public var title: String {
    switch self {
    case .paint(let paint): "\(paint.title) paint"
    case .design(let design): "\(design.title) kit"
    case .sponsor(let sponsor): "\(sponsor.title) sponsor"
    case .lens(let lens): "\(lens.title) lenses"
    case .rims(let rims): "\(rims.title) rims"
    case .tanWalls: "Tan walls"
    }
  }

  public var symbol: String {
    switch self {
    case .paint: "paintpalette.fill"
    case .design, .sponsor: "tshirt.fill"
    case .lens: "eyeglasses"
    case .rims, .tanWalls: "bicycle"
    }
  }
}

/// Which level unlocks each Garage choice. The standard look is all unlocked from the start; looks only, so a level
/// never makes anyone faster.
nonisolated public enum GarageUnlocks {
  /// Everything not listed here is there from level 1.
  public static let schedule: [(level: Int, item: GarageItem)] = [
    (2, .design(.sash)), (3, .paint(.yellow)), (4, .lens(.fire)), (5, .rims(.deep)), (6, .paint(.orange)),
    (7, .sponsor(.klimmer)), (8, .design(.chestHoop)), (9, .paint(.green)), (10, .tanWalls), (11, .lens(.gold)),
    (12, .sponsor(.noordkaap)), (13, .paint(.sand)), (14, .design(.halftone)), (16, .paint(.lilac)), (18, .lens(.violet)),
    (20, .sponsor(.dijkzicht)), (23, .design(.chevron)), (26, .paint(.salmon)), (30, .design(.yoke)),
  ]

  /// The level that unlocks an item: 1 when it's there from the start.
  public static func level(for item: GarageItem) -> Int {
    schedule.first { $0.item == item }?.level ?? 1
  }

  public static func isUnlocked(_ item: GarageItem, at level: Int) -> Bool { self.level(for: item) <= level }

  /// What reaching `level` from `previous` unlocked, in order.
  public static func unlocked(from previous: Int, to level: Int) -> [GarageItem] {
    schedule.filter { $0.level > previous && $0.level <= level }.map(\.item)
  }

  /// The next unlock above `level`, if any.
  public static func next(after level: Int) -> (level: Int, item: GarageItem)? {
    schedule.first { $0.level > level }
  }

  /// How many lockable items there are and how many `level` has.
  public static func count(at level: Int) -> (unlocked: Int, total: Int) {
    (schedule.filter { $0.level <= level }.count, schedule.count)
  }
}
