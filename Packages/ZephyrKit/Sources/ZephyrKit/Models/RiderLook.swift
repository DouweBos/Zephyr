import Foundation

/// How the rider looks in Zephyr Ride, chosen in the Garage: body, skin, hair, kit, gloves, helmet, glasses and bike.
/// Looks only, but for the frame and wheels ridden (`bike`, `wheels`), whose drag and mass the server's shop gives the
/// ride (spec/engine/equipment.md). Kept in the profile so it syncs.
public struct RiderLook: Codable, Hashable, Sendable {
  /// The four bodies Zephyr World rides (world/tools/make_rider.py's VARIANTS, in order).
  public enum Build: Int, Codable, CaseIterable, Sendable {
    case climber, rouleur, woman, sprinter

    public var title: String {
      switch self {
      case .climber: "Climber"
      case .rouleur: "Rouleur"
      case .woman: "Woman"
      case .sprinter: "Sprinter"
      }
    }

    /// The hair each body wears until the rider picks a style (make_rider.py's HAIR).
    public var hairStyle: HairStyle {
      switch self {
      case .climber: .crewCut
      case .rouleur: .swept
      case .woman: .ponytail
      case .sprinter: .tousled
      }
    }
  }

  /// The jersey's printed designs (the ride engine's dressing.wgsl `design`, in order); Hoops and Split are the shop's.
  public enum KitDesign: Int, Codable, CaseIterable, Sendable {
    case sidePanels, sash, chestHoop, halftone, chevron, yoke, hoops, split

    public var title: String {
      switch self {
      case .sidePanels: "Side panels"
      case .sash: "Sash"
      case .chestHoop: "Chest hoop"
      case .halftone: "Halftone"
      case .chevron: "Chevron"
      case .yoke: "Yoke"
      case .hoops: "Hoops"
      case .split: "Split"
      }
    }
  }

  /// The invented sponsors printed on chest and back (rows 3 to 6 of world/tools/make_prints.py's sheet).
  public enum Sponsor: Int, Codable, CaseIterable, Sendable {
    case polderwind, klimmer, noordkaap, dijkzicht

    public var title: String {
      switch self {
      case .polderwind: "Polderwind"
      case .klimmer: "Klimmer"
      case .noordkaap: "Noordkaap"
      case .dijkzicht: "Dijkzicht"
      }
    }
  }

  /// Paints for the kit, helmet, frame, socks and shoes.
  public enum Paint: Int, Codable, CaseIterable, Sendable {
    case salmon, lilac, mint, sky, sand, navy, white, black, red, yellow, green, orange

    public var title: String {
      switch self {
      case .salmon: "Salmon"
      case .lilac: "Lilac"
      case .mint: "Mint"
      case .sky: "Sky"
      case .sand: "Sand"
      case .navy: "Navy"
      case .white: "White"
      case .black: "Black"
      case .red: "Red"
      case .yellow: "Yellow"
      case .green: "Green"
      case .orange: "Orange"
      }
    }
  }

  public enum Skin: Int, Codable, CaseIterable, Sendable {
    case fair, light, olive, tan, deep

    public var title: String {
      switch self {
      case .fair: "Fair"
      case .light: "Light"
      case .olive: "Olive"
      case .tan: "Tan"
      case .deep: "Deep"
      }
    }
  }

  public enum Hair: Int, Codable, CaseIterable, Sendable {
    case black, darkBrown, brown, auburn, blond, grey

    public var title: String {
      switch self {
      case .black: "Black"
      case .darkBrown: "Dark brown"
      case .brown: "Brown"
      case .auburn: "Auburn"
      case .blond: "Blond"
      case .grey: "Grey"
      }
    }
  }

  /// Hair styles, each fitted to every body under the helmet (world/tools/make_rider.py's HAIR_STYLES, in order).
  public enum HairStyle: Int, Codable, CaseIterable, Sendable {
    case crewCut, swept, tousled, bob, ponytail

    public var title: String {
      switch self {
      case .crewCut: "Crew cut"
      case .swept: "Swept crop"
      case .tousled: "Tousled crop"
      case .bob: "Bob"
      case .ponytail: "Ponytail"
      }
    }
  }

  /// Mirrored lens tints.
  public enum Lens: Int, Codable, CaseIterable, Sendable {
    case smoke, blue, fire, gold, violet

    public var title: String {
      switch self {
      case .smoke: "Smoke"
      case .blue: "Blue mirror"
      case .fire: "Fire mirror"
      case .gold: "Gold mirror"
      case .violet: "Violet mirror"
      }
    }
  }

  /// Rim depth, set by the wheels ridden; the wheels' numbers come from the shop, not the depth.
  public enum Rims: Int, Codable, CaseIterable, Sendable {
    case shallow, mid, deep

    public var millimetres: Int { [30, 50, 80][rawValue] }
    public var title: String { "\(millimetres) mm" }
  }

  public var build: Build
  public var skin: Skin
  public var hair: Hair
  /// The hair style chosen in the Garage; until one is, each body wears its own (`Build.hairStyle`).
  public var hairStyle: HairStyle?
  public var jersey: Paint
  public var accent: Paint
  public var design: KitDesign
  public var sponsor: Sponsor
  public var helmet: Paint
  public var lens: Lens
  public var frame: Paint
  /// The second colour the frame's paint fades into toward the back.
  public var fade: Paint
  public var rims: Rims
  public var tanWalls: Bool
  public var socks: Paint
  public var shoes: Paint
  /// Glove colour; nil wears the standard black.
  public var gloves: Paint?
  /// The shop frame and wheels ridden, by id; nil rides the standard ones (Allround on Carbon 50s).
  public var bike: String?
  public var wheels: String?

  public init(
    build: Build = .climber, skin: Skin = .light, hair: Hair = .darkBrown, jersey: Paint = .mint, accent: Paint = .white,
    design: KitDesign = .sidePanels, sponsor: Sponsor = .polderwind, helmet: Paint = .white, lens: Lens = .blue,
    frame: Paint = .black, fade: Paint = .navy, rims: Rims = .mid, tanWalls: Bool = false, socks: Paint = .white,
    shoes: Paint = .white, gloves: Paint? = nil, bike: String? = nil, wheels: String? = nil
  ) {
    self.gloves = gloves
    self.bike = bike
    self.wheels = wheels
    self.build = build
    self.skin = skin
    self.hair = hair
    self.jersey = jersey
    self.accent = accent
    self.design = design
    self.sponsor = sponsor
    self.helmet = helmet
    self.lens = lens
    self.frame = frame
    self.fade = fade
    self.rims = rims
    self.tanWalls = tanWalls
    self.socks = socks
    self.shoes = shoes
  }

  public var wornGloves: Paint { gloves ?? .black }

  /// The frame model the world draws (the ride engine's: 0 Allround, 1 Ascent, 2 Gale).
  public var frameModel: Int { ["ascent": 1, "gale": 2, "gravel": 3][bike ?? ""] ?? 0 }

  /// The style the rider's hair is drawn in: the one chosen, or the body's own.
  public var wornHairStyle: HairStyle { hairStyle ?? build.hairStyle }

  /// The look a rider starts with before visiting the Garage.
  public static let standard = RiderLook()
}

extension AthleteProfile {
  /// The rider's Garage look, or the standard one until they choose.
  public var riderLook: RiderLook { look ?? .standard }
}
