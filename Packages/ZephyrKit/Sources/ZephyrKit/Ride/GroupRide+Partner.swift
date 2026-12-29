import Foundation

nonisolated extension GroupRide {
  /// Dropped more than this many seconds behind your pace partner, they ease to `catchUpShare` of their W/kg until you're
  /// back in their group (within 2.5 s). Your own power is never touched: you close the gap yourself.
  public static let catchUpGapS = 5.0
  public static let catchUpShare = 0.85
  /// Eased this long, the partner rides on at their pace so a steady session's dose isn't lost to waiting.
  public static let longestPartnerWaitS = 45.0

  /// Once a second: whether the partner should ease up to bring you back.
  mutating func watchForYou() {
    guard let status = partnerStatus else { return stopWaiting(rodeOn: false) }
    if status.isWith { return stopWaiting(rodeOn: false) }
    guard status.gapSeconds > Self.catchUpGapS, !partnerRodeOn else { return }
    let since = partnerWaitedSince ?? time
    if time - since >= Self.longestPartnerWaitS { return stopWaiting(rodeOn: true) }
    partnerWaitedSince = since
    partnerWaits = true
  }

  mutating func stopWaiting(rodeOn: Bool) {
    partnerWaits = false
    partnerWaitedSince = nil
    partnerRodeOn = rodeOn
  }

  /// A new pace partner mid-ride, alongside you on the wheel ahead: they take the old partner's place in the ride (or,
  /// riding without one, a free bot's or the last solo rider's), and the group re-forms behind them.
  public mutating func changePartner(to partner: PacePartner) {
    let ftp = (partner.wattsPerKg * PacePartner.kg / 0.72).rounded()
    let hadPartner = partnerIndex != nil
    let slot = partnerIndex
      ?? (riders.count <= Self.maxBots ? riders.count : riders.lastIndex { $0.role == .solo } ?? riders.count - 1)
    var rider = GroupRider(id: slot, name: partner.name, kg: PacePartner.kg, ftp: ftp, distance: you.distance + Self.rowM,
                           lane: Self.yourLane, role: .pacePartner, pace: 0.72, rank: 0, reaction: 0.8, phase: 1.3,
                           holdWattsPerKg: partner.wattsPerKg)
    rider.partnerPace = partner.pace
    rider.speed = you.speed
    rider.heardSpeed = you.speed
    rider.power = partner.wattsPerKg * PacePartner.kg
    if slot < riders.count { riders[slot] = rider } else { riders.append(rider) }
    partnerIndex = slot
    stopWaiting(rodeOn: false)
    guard !hadPartner else { return }
    // The partner leads: the group drops in behind them, strongest first, leaving their wheel to you.
    let group = riders.indices.filter { riders[$0].role == .group && riders[$0].isOnRoad }.sorted { riders[$0].ftp > riders[$1].ftp }
    let places = (1...(group.count + 2)).map { -$0 }.filter { !Self.partnerPlaces.contains($0) }
    for (k, index) in group.enumerated() { riders[index].rank = places[k] }
  }
}

extension RiderLook {
  /// A pace partner's kit and bike: the same yoke design and Polderwind print for all, in their pace's colour, with a
  /// white bike fading into it, so they stand out from the group as Zwift's pace partners do.
  public static func pacePartner(_ pace: PacePartner.Pace) -> RiderLook {
    let paint: Paint = switch pace {
    case .recovery: .mint
    case .endurance: .sky
    case .tempo: .yellow
    case .sweetSpot: .orange
    }
    return RiderLook(build: pace == .tempo ? .woman : .rouleur, skin: pace == .endurance ? .tan : .light, hair: .brown, jersey: paint,
                     accent: .white, design: .yoke, sponsor: .polderwind, helmet: paint, lens: .smoke, frame: .white, fade: paint,
                     rims: .deep, tanWalls: true, socks: paint, shoes: .white)
  }
}
