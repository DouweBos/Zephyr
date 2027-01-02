import Foundation
import Synchronization

/// The ride's sound, rendered sample by sample from `SoundLevels`: synthesized where following the ride matters (wind
/// rush, the chain, every tick, stone and plank at the speed), with CC0 recordings layered in for the crowds, the
/// country, the weather, the tyres' body on rough roads and the freewheel's clicks once the app has `load`ed them. The
/// app's audio engine pulls stereo blocks from `render` on its audio thread while the ride sets levels and cues.
nonisolated public final class SoundSynth: Sendable {
  private struct Inbox {
    var levels = SoundLevels()
    var cues: [SoundCue] = []
    var volume = Float(0.8)
    var chimes = Float(0.8)
  }

  private let inbox = Mutex(Inbox())
  private let state: Mutex<SynthState>
  public let sampleRate: Double

  public init(sampleRate: Double) {
    self.sampleRate = sampleRate
    state = Mutex(SynthState(sampleRate: Float(sampleRate)))
  }

  public func set(_ levels: SoundLevels) {
    inbox.withLock { $0.levels = levels }
  }

  /// 0 silent to 1 full, the chimes with everything else.
  public func setVolume(_ volume: Double) {
    setVolume(volume, mode: .on)
  }

  /// The volume as `mode` shares it out: chimes only rings the bells at `volume` and silences the rest.
  public func setVolume(_ volume: Double, mode: SoundMode) {
    let v = Float(min(max(volume, 0), 1))
    inbox.withLock {
      $0.volume = v * Float(mode.worldGain)
      $0.chimes = v * Float(mode.chimeGain)
    }
  }

  /// Hands over a decoded recording; from then on it plays in place of (or under) that layer's synthesized voice.
  public func load(_ clip: SoundClip, as recording: SoundRecording) {
    let storage = ClipStorage(clip.samples)
    state.withLock { $0.recorded.load(storage, sampleRate: clip.sampleRate, as: recording) }
  }

  public func cue(_ cue: SoundCue) {
    inbox.withLock { if $0.cues.count < 8 { $0.cues.append(cue) } }
  }

  /// Fills `frames` samples of each channel. Called on the audio thread.
  public func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
    let (levels, cues, volume, chimes) = inbox.withLock { box -> (SoundLevels, [SoundCue], Float, Float) in
      guard !box.cues.isEmpty else { return (box.levels, [], box.volume, box.chimes) }
      defer { box.cues = [] }
      return (box.levels, box.cues, box.volume, box.chimes)
    }
    state.withLock { synth in
      for cue in cues { synth.ring(cue) }
      // In blocks no longer than the recordings' buffers.
      var done = 0
      while done < frames {
        let n = min(SynthState.maxBlock, frames - done)
        synth.render(frames: n, levels: levels, volume: volume, chimes: chimes, left: left + done, right: right + done)
        done += n
      }
    }
  }
}

/// Everything the synth keeps between blocks; touched only under `SoundSynth`'s lock, on the audio thread.
nonisolated struct SynthState {
  static let maxBlock = 512
  let rate: Float
  var recorded: Recordings
  var noise = Noise32(seed: 0x5EED)
  // Gains, eased so changes never click.
  var freewheelGain, drivetrainGain, tyreGain, windGain, rainGain, gustGain, crowdGain, masterGain, chimeGain: Smoothed
  var surfaceMix: [Smoothed]
  var ambienceMix: [Smoothed]
  var nightGain: Smoothed
  // The drivetrain and tyres.
  var pawls = Pulses(), pawlStrike: Strike, pawlRing: SVF, pawlRing2: SVF
  var meshPhase = Float(0), strokePhase = Float(0), chainBand: SVF
  var roll: SVF, grit = Pulses(), gritStrike: Strike, gritBand: SVF
  var stones = Pulses(), stoneStrike: Strike, stoneThump: SVF, rattleStrike: Strike, rattleBand: SVF
  var planks = Pulses(), plankStrike: Strike, plankThump: SVF, plankHollow: SVF
  var crunch: SVF, crunchHigh: SVF
  // Air, weather and country.
  var windLeft: SVF, windRight: SVF, gustPhase = Float(0), gustBand: SVF
  var rainHigh: SVF, drops = Pulses(), dropStrike: Strike, dropBand: SVF
  var brown = Float(0), swellPhase = Float(0), sea: SVF
  var howl: SVF, howlPhase = Float(0), leaves: SVF
  var birds = [Caller](repeating: Caller(), count: 3), birdWait = Float(1)
  var gull = Caller(), gullWait = Float(5)
  var cricketPhase = Float(0), cricketGate = Float(0)
  // Crowds and bells.
  var formants: [SVF], formantsRight: [SVF], babble = [Float](repeating: 0, count: 4)
  var claps = Pulses(), clapStrike: Strike, clapBand: SVF
  var bells: [Bell]
  // A town square's chatter.
  var chatter: [Chatter], murmurGain: Smoothed, hubbub: SVF
  var counter = 0

  init(sampleRate: Float) {
    rate = sampleRate
    recorded = Recordings(maxFrames: Self.maxBlock, outputRate: Double(sampleRate))
    func ease(_ s: Float) -> Smoothed { Smoothed(seconds: s, sampleRate: sampleRate) }
    func filter(_ hz: Float, _ q: Float) -> SVF { SVF(cutoff: hz, q: q, sampleRate: sampleRate) }
    func strike(_ s: Float) -> Strike { Strike(seconds: s, sampleRate: sampleRate) }
    freewheelGain = ease(0.08); drivetrainGain = ease(0.15); tyreGain = ease(0.1); windGain = ease(0.3)
    rainGain = ease(1.5); gustGain = ease(2); crowdGain = ease(0.8); masterGain = ease(0.05); chimeGain = ease(0.05)
    surfaceMix = (0..<RoadSurface.allCases.count).map { _ in ease(0.25) }
    ambienceMix = (0..<Ambience.allCases.count).map { _ in ease(3) }
    nightGain = ease(5)
    pawlStrike = strike(0.0015); pawlRing = filter(3_300, 9); pawlRing2 = filter(5_400, 7)
    chainBand = filter(1_600, 1.2)
    roll = filter(400, 0.6); gritStrike = strike(0.002); gritBand = filter(1_800, 2)
    stoneStrike = strike(0.012); stoneThump = filter(115, 3.5); rattleStrike = strike(0.025); rattleBand = filter(2_900, 3)
    plankStrike = strike(0.02); plankThump = filter(88, 5); plankHollow = filter(330, 4)
    crunch = filter(750, 1.5); crunchHigh = filter(2_400, 0.8)
    windLeft = filter(300, 0.7); windRight = filter(300, 0.7); gustBand = filter(420, 0.8)
    rainHigh = filter(1_200, 0.7); dropStrike = strike(0.003); dropBand = filter(3_200, 3)
    sea = filter(520, 0.6); howl = filter(450, 4); leaves = filter(3_000, 0.7)
    formants = [filter(600, 3), filter(1_250, 3.5), filter(2_600, 4)]
    formantsRight = [filter(640, 3), filter(1_180, 3.5), filter(2_500, 4)]
    clapStrike = strike(0.008); clapBand = filter(1_500, 1.5)
    bells = (0..<6).map { _ in Bell(sampleRate: sampleRate) }
    chatter = (0..<8).map { Chatter(sampleRate: sampleRate, pan: 0.15 + 0.1 * Float($0), pitch: $0 % 2 == 0 ? 120 : 210) }
    murmurGain = ease(1.5); hubbub = filter(550, 0.8)
  }

  mutating func ring(_ cue: SoundCue) {
    let notes: [Float] = switch cue {
    case .intervalChange: [1_318.5, 1_975.5]
    case .segmentStart: [880, 1_318.5]
    case .segmentFinish: [1_046.5, 1_318.5, 1_568]
    }
    let gap = Int(rate * 0.11)
    var free = bells.indices.filter { !bells[$0].isRinging }
    if free.count < notes.count { free = Array(bells.indices) }
    for (i, hz) in notes.enumerated() { bells[free[i]].strike(hz: hz, after: 1 + i * gap) }
  }

  mutating func render(frames: Int, levels l: SoundLevels, volume: Float, chimes: Float,
                       left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
    let speed = Float(l.speed)
    // Pitches follow the speed; filters retune once a block.
    roll.tune(cutoff: 220 + speed * 45, q: 0.6, sampleRate: rate)
    windLeft.tune(cutoff: 140 + speed * 60, q: 0.7, sampleRate: rate)
    windRight.tune(cutoff: 150 + speed * 58, q: 0.7, sampleRate: rate)
    howlPhase += Float(frames) / rate * 0.05
    howl.tune(cutoff: 380 + 160 * sin(howlPhase * 2 * .pi), q: 4, sampleRate: rate)
    let surface = Int(l.surface.soundSurface.rawValue), ambience = Int(l.ambience.rawValue)
    let stonePitch: Float = l.surface == .bricks ? 0.1 : 0.15
    let daylight = Float(l.daylight)
    let has = fillRecordings(frames: frames, levels: l)
    if l.murmur > 0.001 || murmurGain.value > 0.001 {
      for v in chatter.indices { chatter[v].step(frames: frames, sampleRate: rate, noise: &noise) }
    }
    for i in 0..<frames {
      let fw = freewheelGain.toward(Float(l.freewheel)), dt = drivetrainGain.toward(Float(l.drivetrain))
      let ty = tyreGain.toward(Float(l.tyres)), wi = windGain.toward(Float(l.wind))
      let rn = rainGain.toward(Float(l.rain)), gu = gustGain.toward(Float(l.gusts)), cr = crowdGain.toward(Float(l.crowd))
      let master = masterGain.toward(volume), chimeMaster = chimeGain.toward(chimes)
      let night = nightGain.toward(daylight < 0.35 ? 1 : 0)
      var mono = Float(0), sideL = Float(0), sideR = Float(0)

      // Freewheel: each pawl clicks on the ratchet, a short ring of steel.
      if fw > 0.0005 {
        if pawls.tick(rate: Float(l.freewheelRate), sampleRate: rate, jitter: 0.15, noise: &noise) {
          if has.clicks { recorded.click(&noise, gain: 0.6 + 0.4 * noise.unit()) } else { pawlStrike.hit() }
        }
        if has.clicks {
          mono += recorded.clicks() * fw * RecordedMix.freewheel
        } else {
          let x = pawlStrike.next() * noise.next()
          mono += (pawlRing.run(x).band * 0.5 + pawlRing2.run(x).band * 0.35) * fw
        }
      }
      // Chain over the teeth: a whir pulsing with the tooth mesh, louder on each downstroke.
      if dt > 0.0005 {
        meshPhase = (meshPhase + Float(l.meshHz) / rate).truncatingRemainder(dividingBy: 1)
        strokePhase = (strokePhase + Float(l.strokeHz) / rate).truncatingRemainder(dividingBy: 1)
        let stroke = 0.7 + 0.3 * sin(strokePhase * 2 * .pi)
        let mesh = 0.6 + 0.4 * sin(meshPhase * 2 * .pi)
        mono += (chainBand.run(noise.next()).band * mesh * 0.7 + sin(meshPhase * 2 * .pi) * 0.07) * stroke * dt
      }
      // Tyres: a roar for every surface, and its own strikes over it.
      if ty > 0.0005 {
        let w0 = surfaceMix[0].toward(surface == 0 ? 1 : 0), w1 = surfaceMix[1].toward(surface == 1 ? 1 : 0)
        let w2 = surfaceMix[2].toward(surface == 2 ? 1 : 0), w3 = surfaceMix[3].toward(surface == 3 ? 1 : 0)
        let w4 = surfaceMix[4].toward(surface == 4 ? 1 : 0), w5 = surfaceMix[5].toward(surface == 5 ? 1 : 0)
        var tyre = roll.run(noise.next()).low * 1.4
        if w1 + w3 > 0.01, grit.tick(rate: speed * 28, sampleRate: rate, jitter: 0.9, noise: &noise) {
          gritStrike.hit(noise.unit())
        }
        tyre += gritBand.run(gritStrike.next() * noise.next()).band * 2.2 * (w1 + w3 * 0.5)
        if w2 + w4 > 0.01, stones.tick(rate: speed / stonePitch, sampleRate: rate, jitter: 0.6, noise: &noise) {
          stoneStrike.hit(0.5 + 0.5 * noise.unit())
          if noise.unit() < 0.35 { rattleStrike.hit(noise.unit()) }
        }
        let stone = stoneStrike.next()
        // Recorded cobbles and gravel give the body; the synth's strikes keep time with the speed over them.
        let strikes = has.cobbles ? RecordedMix.cobbleStrikes : 1
        tyre += (stoneThump.run(stone * noise.next()).band * 3.2 + rattleBand.run(rattleStrike.next() * noise.next()).band * 2.2)
          * (w2 * strikes + w4 * 0.55)
        if has.cobbles { tyre += recorded.left(.cobbles, i) * RecordedMix.cobbles * w2 }
        if w3 > 0.01 {
          let c = noise.next() * (noise.unit() < 0.08 + 0.02 * min(speed, 12) ? 1 : 0.1)
          let crunchy = has.gravel ? RecordedMix.gravelCrunch : 1
          tyre += (crunch.run(c).band * 1.2 + crunchHigh.run(c).high * 0.45) * w3 * crunchy
          if has.gravel { tyre += recorded.left(.gravel, i) * RecordedMix.gravel * w3 }
        }
        if w5 > 0.01, planks.tick(rate: speed / 0.18, sampleRate: rate, jitter: 0.05, noise: &noise) { plankStrike.hit() }
        let plank = plankStrike.next() * (0.6 + 0.4 * noise.next())
        tyre += (plankThump.run(plank).band * 1.4 + plankHollow.run(plank).band * 1.6) * w5
        mono += tyre * ty * (w0 + w1 + w2 + w3 + w4 + w5)
      }
      // Air past the ears, a touch different in each.
      if wi > 0.0005 {
        sideL += windLeft.run(noise.next()).low * wi * 2.25
        sideR += windRight.run(noise.next()).low * wi * 2.25
      }
      // The country: birds by day and crickets by night in the fields and woods, the sea and gulls, the pass's wind.
      let fields = ambienceMix[0].toward(ambience == 0 ? Float(l.ambienceLevel) : 0)
      let woods = ambienceMix[1].toward(ambience == 1 ? Float(l.ambienceLevel) : 0)
      let coast = ambienceMix[2].toward(ambience == 2 ? Float(l.ambienceLevel) : 0)
      let pass = ambienceMix[3].toward(ambience == 3 ? Float(l.ambienceLevel) : 0)
      if counter % 64 == 0 {
        let step = 64 / rate
        birdWait -= step
        if birdWait <= 0 {
          // Birds sing as often as the country loudest round the rider has them.
          let every = fields >= max(woods, coast, pass) ? 1.6 : woods >= max(coast, pass) ? 0.55 : coast >= pass ? 3.5 : 7
          birdWait = Float(every) * (0.4 + 1.2 * noise.unit())
          if daylight > 0.3, let free = birds.indices.first(where: { !birds[$0].isSinging }) { birds[free].bird(&noise) }
        }
        gullWait -= step
        if gullWait <= 0 {
          gullWait = 5 + 9 * noise.unit()
          if coast > 0.05, daylight > 0.3 { gull.gullCall(&noise) }
        }
      }
      // Synthesized birds sing only where there's no recording of them.
      let song = has.birds ? 0 : (fields + woods * 1.3 + coast * 0.4 + pass * 0.15) * (1 - night) * 0.8
      if has.birds {
        let meadow = (fields + pass * 0.2) * (1 - night) * RecordedMix.fields, wood = woods * (1 - night) * RecordedMix.woods
        sideL += recorded.left(.fields, i) * meadow + recorded.left(.woods, i) * wood
        sideR += recorded.right(.fields, i) * meadow + recorded.right(.woods, i) * wood
      }
      for b in birds.indices where birds[b].isSinging {
        let s = birds[b].next(sampleRate: rate) * song
        sideL += s * (1 - birds[b].pan)
        sideR += s * birds[b].pan
      }
      if gull.isSinging, !has.coast {
        let s = gull.next(sampleRate: rate) * coast * 0.25
        sideL += s * (1 - gull.pan)
        sideR += s * gull.pan
      }
      if night > 0.01, fields + woods > 0.01, has.night {
        let g = night * (fields + woods) * RecordedMix.night
        sideL += recorded.left(.night, i) * g
        sideR += recorded.right(.night, i) * g
      } else if night > 0.01, fields + woods > 0.01 {
        cricketPhase = (cricketPhase + 4_600 / rate).truncatingRemainder(dividingBy: 1)
        cricketGate = (cricketGate + 1.3 / rate).truncatingRemainder(dividingBy: 1)
        let chirp = cricketGate < 0.3 ? max(0, sin(cricketGate * 30 * 2 * .pi)) : 0
        mono += sin(cricketPhase * 2 * .pi) * chirp * night * (fields + woods) * 0.2
      }
      brown = brown * 0.996 + noise.next() * 0.04
      if coast > 0.001, has.coast {
        sideL += recorded.left(.coast, i) * coast * RecordedMix.coast
        sideR += recorded.right(.coast, i) * coast * RecordedMix.coast
      } else if coast > 0.001 {
        swellPhase = (swellPhase + 0.11 / rate).truncatingRemainder(dividingBy: 1)
        let swell = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(swellPhase * 2 * .pi), 2)
        mono += sea.run(brown + noise.next() * 0.15).low * swell * coast * 0.55
      }
      if pass > 0.001, has.pass {
        sideL += recorded.left(.pass, i) * pass * RecordedMix.pass
        sideR += recorded.right(.pass, i) * pass * RecordedMix.pass
      } else if pass > 0.001 {
        mono += howl.run(noise.next()).band * pass * 0.3 + brown * pass * 0.35
      }
      if woods + fields > 0.001, has.leaves {
        // The recording has its own gusts; the weather's wind turns it up.
        let g = (woods + fields * 0.35) * (0.35 + gu) * RecordedMix.leaves
        sideL += recorded.left(.leaves, i) * g
        sideR += recorded.right(.leaves, i) * g
      } else if woods + fields > 0.001 {
        gustPhase = (gustPhase + 0.07 / rate).truncatingRemainder(dividingBy: 1)
        let rustle = (0.3 + 0.7 * pow(0.5 + 0.5 * sin(gustPhase * 2 * .pi), 3)) * (0.3 + gu)
        sideL += leaves.run(noise.next()).high * rustle * (woods * 0.12 + fields * 0.04)
      }
      // Weather: the wind in gusts and the hiss and patter of rain.
      if gu > 0.001 {
        let swell = 0.4 + 0.6 * pow(0.5 + 0.5 * sin(gustPhase * 2 * .pi * 0.7), 2)
        mono += gustBand.run(noise.next()).low * gu * swell * 0.85
      }
      if rn > 0.001 {
        // A recorded shower in place of the hiss, with a few synthesized drops close by.
        let hiss = has.rain ? 0 : rainHigh.run(noise.next()).high * rn * 0.11
        if has.rain {
          sideL += recorded.left(.rain, i) * rn * RecordedMix.rain
          sideR += recorded.right(.rain, i) * rn * RecordedMix.rain
        }
        if drops.tick(rate: 60 * rn, sampleRate: rate, jitter: 0.95, noise: &noise) { dropStrike.hit(noise.unit()) }
        let drop = dropBand.run(dropStrike.next() * noise.next()).band * rn * 0.75 * (has.rain ? RecordedMix.drops : 1)
        sideL += hiss + drop
        sideR += hiss * 0.9 + drop * 0.3
      }
      // Crowds: many voices through the vowels' formants, swelling and falling, with clapping.
      if cr > 0.001, has.crowd {
        sideL += recorded.left(.crowd, i) * cr * RecordedMix.crowd
        sideR += recorded.right(.crowd, i) * cr * RecordedMix.crowd
      } else if cr > 0.001 {
        if counter % 256 == 0 {
          for v in babble.indices { babble[v] = max(0, min(1, babble[v] + noise.next() * 0.25)) }
        }
        let swell = (babble[0] + babble[1] + babble[2] + babble[3]) * 0.25
        let nl = noise.next(), nr = noise.next()
        let voicesL = formants[0].run(nl).band * 1.0 + formants[1].run(nl).band * 0.7 + formants[2].run(nl).band * 0.35
        let voicesR = formantsRight[0].run(nr).band * 1.0 + formantsRight[1].run(nr).band * 0.7
          + formantsRight[2].run(nr).band * 0.35
        if claps.tick(rate: 25 * cr, sampleRate: rate, jitter: 0.95, noise: &noise) { clapStrike.hit(0.4 + 0.6 * noise.unit()) }
        let clap = clapBand.run(clapStrike.next() * noise.next()).band * 2
        sideL += (voicesL * (0.4 + swell) + clap) * cr * 0.6
        sideR += (voicesR * (0.4 + swell) + clap * 0.7) * cr * 0.6
      }
      // A town square: people talking, a murmur of voices left and right over a soft hubbub.
      let mu = murmurGain.toward(Float(l.murmur))
      if mu > 0.001 {
        var talkL = Float(0), talkR = Float(0)
        for v in chatter.indices {
          let s = chatter[v].next(&noise, sampleRate: rate)
          talkL += s * (1 - chatter[v].pan)
          talkR += s * chatter[v].pan
        }
        let hum = hubbub.run(brown * 3 + noise.next() * 0.2).band * 0.5
        sideL += (talkL * 0.35 + hum) * mu
        sideR += (talkR * 0.35 + hum) * mu
      }
      // Cues ring over everything, at their own volume so chimes only can keep them.
      var bell = Float(0)
      for b in bells.indices where bells[b].isRinging { bell += bells[b].next(sampleRate: rate) }
      let chime = bell * 0.18 * chimeMaster
      counter &+= 1
      // A soft clip keeps a pile-up of layers from ever overloading.
      left[i] = Self.clip((mono + sideL) * master + chime)
      right[i] = Self.clip((mono + sideR) * master + chime)
    }
  }

  static func clip(_ x: Float) -> Float {
    x / (1 + abs(x))
  }
}
