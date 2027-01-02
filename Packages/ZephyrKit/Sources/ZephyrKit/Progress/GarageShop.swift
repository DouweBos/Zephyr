import Foundation

/// The Garage's shop as the server answers it in its progression's Garage part: the drop balance and every frame,
/// wheelset and shop kit with its numbers, stars, price, level, whether it's owned and a staged frame's stage. The
/// server works all of it out (spec/engine/equipment.md); nothing here prices, stages or awards anything.
nonisolated public struct GarageShop: Codable, Hashable, Sendable {
  public struct Drops: Codable, Hashable, Sendable {
    public let balance: Int
    public let earned: Int
    public let spent: Int

    public init(balance: Int, earned: Int, spent: Int) {
      self.balance = balance
      self.earned = earned
      self.spent = spent
    }
  }

  public enum Slot: String, Codable, Sendable { case frame, wheels, kit }

  public struct Stage: Codable, Hashable, Sendable {
    public let number: Int
    public let of: Int
    public let km: Double
    public let nextKm: Double?
    /// What the next stage gives ("−0.06 kg").
    public let next: String?

    public init(number: Int, of: Int, km: Double, nextKm: Double? = nil, next: String? = nil) {
      self.number = number
      self.of = of
      self.km = km
      self.nextKm = nextKm
      self.next = next
    }

    public var isComplete: Bool { nextKm == nil }
    /// Share of the way from this stage's kilometres to the next, 0–1; 1 once complete.
    public func progress(from start: Double) -> Double {
      guard let nextKm, nextKm > start else { return 1 }
      return min(1, max(0, (km - start) / (nextKm - start)))
    }
  }

  public struct Item: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let slot: Slot
    public let name: String
    public let kind: String
    /// What the world draws: a frame model number, a wheelset's rims (`shallow`, `mid`, `deep`), a kit's `design.<case>`.
    public let model: String
    /// A frame's tyres, `gravel` for the gravel frame's wide ones; nil: road tyres.
    public let tyres: String?
    public let cdaDelta: Double?
    public let kg: Double?
    public let aeroStars: Double?
    public let weightStars: Double?
    public let price: Int
    public let level: Int
    public let owned: Bool
    public let stage: Stage?

    public init(id: String, slot: Slot, name: String, kind: String, model: String, tyres: String? = nil, cdaDelta: Double? = nil,
                kg: Double? = nil, aeroStars: Double? = nil, weightStars: Double? = nil, price: Int, level: Int, owned: Bool, stage: Stage? = nil) {
      self.id = id
      self.slot = slot
      self.name = name
      self.kind = kind
      self.model = model
      self.tyres = tyres
      self.cdaDelta = cdaDelta
      self.kg = kg
      self.aeroStars = aeroStars
      self.weightStars = weightStars
      self.price = price
      self.level = level
      self.owned = owned
      self.stage = stage
    }

    /// The wheelset's rim depth, for the look.
    public var rims: RiderLook.Rims? {
      guard slot == .wheels else { return nil }
      return ["shallow": .shallow, "mid": .mid, "deep": .deep][model]
    }

    /// The kit design a shop kit item is.
    public var design: RiderLook.KitDesign? {
      guard slot == .kit else { return nil }
      return RiderLook.KitDesign.allCases.first { "design.\($0)" == model }
    }

    /// The frame model number the world draws.
    public var frameModel: Int? { slot == .frame ? Int(model) : nil }
  }

  public let drops: Drops
  public let items: [Item]

  public init(drops: Drops, items: [Item]) {
    self.drops = drops
    self.items = items
  }

  public func item(_ id: String) -> Item? { items.first { $0.id == id } }
  public var frames: [Item] { items.filter { $0.slot == .frame } }
  public var wheels: [Item] { items.filter { $0.slot == .wheels } }
  public var kit: [Item] { items.filter { $0.slot == .kit } }

  /// The shop kit item that sells `design`, while it isn't the rider's.
  public func unowned(_ design: RiderLook.KitDesign) -> Item? { kit.first { $0.design == design && !$0.owned } }

  public static let standardFrame = "allround"
  public static let standardWheels = "carbon50"

  /// The frame and wheels the look rides: what it chose if the rider owns it, the standard otherwise.
  public func ridden(_ look: RiderLook) -> (frame: Item, wheels: Item)? {
    let pick = { (id: String?, standard: String) -> Item? in
      id.flatMap(item).flatMap { $0.owned ? $0 : nil } ?? item(standard)
    }
    guard let frame = pick(look.bike, Self.standardFrame), let wheels = pick(look.wheels, Self.standardWheels) else { return nil }
    return (frame, wheels)
  }

  /// What a ride takes from the Garage: the frame and wheels it names to the server, and their drag and mass.
  public func rideBike(_ look: RiderLook) -> RideBike? {
    guard let (frame, wheels) = ridden(look) else { return nil }
    return RideBike(frame: frame.id, wheels: wheels.id, cdaDelta: (frame.cdaDelta ?? 0) + (wheels.cdaDelta ?? 0),
                    kg: (frame.kg ?? 0) + (wheels.kg ?? 0), tyres: frame.tyres ?? "road")
  }

  /// Why an item can't be bought now, or nil when it can.
  public func refusal(_ item: Item, level: Int) -> String? {
    if item.owned { return nil }
    if level < item.level { return "Level \(item.level)" }
    if drops.balance < item.price { return "\((item.price - drops.balance).formatted()) more drops" }
    return nil
  }
}

/// The bike a ride rides: the Garage's frame and wheels by id, and their drag (m² against the standard bike) and mass.
nonisolated public struct RideBike: Codable, Hashable, Sendable {
  public let frame: String
  public let wheels: String
  public let cdaDelta: Double
  public let kg: Double
  /// The ride engine's `Tyres`: `road` or `gravel`.
  public let tyres: String

  public init(frame: String, wheels: String, cdaDelta: Double, kg: Double, tyres: String = "road") {
    self.frame = frame
    self.wheels = wheels
    self.cdaDelta = cdaDelta
    self.kg = kg
    self.tyres = tyres
  }

  /// The claim an uploaded ride makes; the server keeps it only for items the rider owns.
  public var claim: Activity.Bike { Activity.Bike(frame: frame, wheels: wheels) }
}

extension GarageShop {
  /// A rider with drops to spend, a Gale part-way up its stages and a Hoops kit bought, for previews and tests.
  public static let preview = GarageShop(
    drops: Drops(balance: 21_850, earned: 61_850, spent: 40_000),
    items: [
      Item(id: "allround", slot: .frame, name: "Allround", kind: "All-round", model: "0", cdaDelta: 0, kg: 6.5, aeroStars: 2,
           weightStars: 2.5, price: 0, level: 1, owned: true),
      Item(id: "ascent", slot: .frame, name: "Ascent", kind: "Climbing", model: "1", cdaDelta: 0.002, kg: 5.85, aeroStars: 1.5,
           weightStars: 4.5, price: 30_000, level: 6, owned: false, stage: Stage(number: 1, of: 5, km: 0, nextKm: 50, next: "−0.06 kg")),
      Item(id: "gale", slot: .frame, name: "Gale", kind: "Aero", model: "2", cdaDelta: -0.009, kg: 6.9, aeroStars: 4,
           weightStars: 1.5, price: 40_000, level: 10, owned: true,
           stage: Stage(number: 3, of: 5, km: 212, nextKm: 300, next: "−0.001 m² CdA")),
      Item(id: "gravel", slot: .frame, name: "Gravel", kind: "Gravel", model: "3", tyres: "gravel", cdaDelta: 0.02, kg: 7.6,
           aeroStars: 1, weightStars: 1, price: 20_000, level: 3, owned: false),
      Item(id: "alloy30", slot: .wheels, name: "Alloy 30", kind: "Training", model: "shallow", cdaDelta: 0.003, kg: 1.85,
           aeroStars: 1, weightStars: 1.5, price: 0, level: 1, owned: true),
      Item(id: "carbon50", slot: .wheels, name: "Carbon 50", kind: "All-round", model: "mid", cdaDelta: 0, kg: 1.5, aeroStars: 2.5,
           weightStars: 3.5, price: 0, level: 1, owned: true),
      Item(id: "climb30", slot: .wheels, name: "Climb 30", kind: "Climbing", model: "shallow", cdaDelta: 0.002, kg: 1.25,
           aeroStars: 1.5, weightStars: 4.5, price: 18_000, level: 4, owned: false),
      Item(id: "deep80", slot: .wheels, name: "Deep 80", kind: "Aero", model: "deep", cdaDelta: -0.006, kg: 1.7, aeroStars: 5,
           weightStars: 2, price: 25_000, level: 5, owned: false),
      Item(id: "kit.hoops", slot: .kit, name: "Hoops", kind: "Kit design", model: "design.hoops", price: 12_000, level: 1, owned: false),
      Item(id: "kit.split", slot: .kit, name: "Split", kind: "Kit design", model: "design.split", price: 15_000, level: 1, owned: false),
    ])
}

extension ZephyrAPI {
  /// Buys one item of the Garage's shop with drops; a refusal comes back as `APIError.refused` with its reason.
  public func buyGarageItem(_ id: String) async throws -> GarageShop {
    struct Answer: Decodable { let shop: GarageShop }
    let answer: Answer = try await send("POST", "api/garage/buy", body: ["item": id])
    return answer.shop
  }
}
