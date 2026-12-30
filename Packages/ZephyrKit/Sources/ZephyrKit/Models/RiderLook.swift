import Foundation

/// How the rider looks in Zephyr Ride, chosen in the Garage: body, skin, hair, kit, helmet, glasses and bike. Purely
/// cosmetic: nothing here changes the ride's physics, in ERG or SIM. Kept in the profile so it syncs.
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

  /// The jersey's printed designs (world/shaders/kit.gdshader's `design`, in order).
  public enum KitDesign: Int, Codable, CaseIterable, Sendable {
    case sidePanels, sash, chestHoop, halftone, chevron, yoke

    public var title: String {
      switch self {
      case .sidePanels: "Side panels"
      case .sash: "Sash"
      case .chestHoop: "Chest hoop"
      case .halftone: "Halftone"
      case .chevron: "Chevron"
      case .yoke: "Yoke"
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

  /// Rim depth: looks only. Zephyr's physics has one bike, so deep rims are no faster on the flat nor heavier uphill.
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

  public init(
    build: Build = .climber, skin: Skin = .light, hair: Hair = .darkBrown, jersey: Paint = .mint, accent: Paint = .white,
    design: KitDesign = .sidePanels, sponsor: Sponsor = .polderwind, helmet: Paint = .white, lens: Lens = .blue,
    frame: Paint = .black, fade: Paint = .navy, rims: Rims = .mid, tanWalls: Bool = false, socks: Paint = .white,
    shoes: Paint = .white
  ) {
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

  /// The style the rider's hair is drawn in: the one chosen, or the body's own.
  public var wornHairStyle: HairStyle { hairStyle ?? build.hairStyle }

  /// The look a rider starts with before visiting the Garage.
  public static let standard = RiderLook()
}

extension AthleteProfile {
  /// The rider's Garage look, or the standard one until they choose.
  public var riderLook: RiderLook { look ?? .standard }
}
