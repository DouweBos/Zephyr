// Ride/RustWorld/RiderKits.swift
// Zephyr
//
// The riders' kits handed to the ride engine (ride_engine_dress): you in your Garage look, the bunch in the theme's
// palette, a pace partner in their pace's kit. Only colours: the engine paints Zephyr World's bodies and bikes with them.

import Foundation
import SwiftUI
import ZephyrKit

enum RiderKits {
    /// The most riders a ride draws round you, as the engine's group carries.
    static let bots = 15

    /// You (index 0) and every bot a ride can carry, with the partner at `partner` dressed for their pace.
    static func all(look: RiderLook?, partner: (index: Int, pace: PacePartner.Pace)? = nil) -> String {
        var kits = [you(look)]
        for k in 0..<bots {
            if let partner, partner.index == k + 1 {
                kits.append(kit(index: k + 1, look: .pacePartner(partner.pace)))
            } else {
                kits.append(bot(k))
            }
        }
        return encode(kits)
    }

    /// Only you, for the Garage's stage.
    static func you(look: RiderLook) -> String { encode([you(look)]) }

    private static func you(_ look: RiderLook?) -> [String: Any] {
        look.map { kit(index: 0, look: $0) } ?? kit(index: 0, build: .climber, jersey: Theme.World.jersey)
    }

    /// The bunch's kits, varied by their place as the app always dressed them.
    private static func bot(_ k: Int) -> [String: Any] {
        let kits = Theme.World.kits, skins = Theme.World.skins, frames = Theme.World.frames
        let accents = [Theme.World.helmet, Theme.World.bibs, kits[(k + 3) % kits.count]]
        let builds = RiderLook.Build.allCases
        return kit(index: k + 1, build: builds[(k + 1) % builds.count], jersey: kits[k % kits.count],
                   accent: accents[k % accents.count], skin: skins[(k * 2 + 1) % skins.count],
                   hair: k % 2 == 0 ? Theme.World.trunk : Theme.World.tyre, frame: frames[(k * 3 + 1) % frames.count])
    }

    private static func kit(index: Int, look: RiderLook) -> [String: Any] {
        var kit = kit(index: index, build: look.build, jersey: Theme.World.kit(look.jersey), accent: Theme.World.kit(look.accent),
                      skin: Theme.World.skin(look.skin), hair: Theme.World.hair(look.hair), frame: Theme.World.kit(look.frame),
                      helmet: Theme.World.kit(look.helmet), lens: Theme.World.lens(look.lens), socks: Theme.World.kit(look.socks),
                      shoes: Theme.World.kit(look.shoes))
        kit["look"] = [
            "design": look.design.rawValue, "sponsor": look.sponsor.rawValue, "helmet": rgb(Theme.World.kit(look.helmet)),
            "lens": rgb(Theme.World.lens(look.lens)), "hair": rgb(Theme.World.hair(look.hair)), "fade": rgb(Theme.World.kit(look.fade)),
            "rims": look.rims.millimetres, "tanWalls": look.tanWalls, "hairStyle": look.wornHairStyle.rawValue
        ] as [String: Any]
        return kit
    }

    private static func kit(index: Int, build: RiderLook.Build, jersey: Color, accent: Color = Theme.World.helmet,
                            skin: Color = Theme.World.skin, hair: Color = Theme.World.trunk, frame: Color = Theme.World.frame,
                            helmet: Color = Theme.World.helmet, lens: Color = Theme.World.tyre, socks: Color = Theme.World.helmet,
                            shoes: Color = Theme.World.helmet) -> [String: Any] {
        ["index": index, "build": build.rawValue, "frameScale": build.frameScale, "jersey": rgb(jersey), "accent": rgb(accent),
         "skin": rgb(skin), "hair": rgb(hair), "frame": rgb(frame), "helmet": rgb(helmet), "lens": rgb(lens), "socks": rgb(socks),
         "shoes": rgb(shoes), "bibs": rgb(Theme.World.bibs), "rubber": rgb(Theme.World.tyre)]
    }

    private static func rgb(_ color: Color) -> [Float] {
        let c = color.resolve(in: EnvironmentValues())
        return [c.red, c.green, c.blue]
    }

    private static func encode(_ kits: [[String: Any]]) -> String {
        (try? JSONSerialization.data(withJSONObject: kits, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    /// The hour and weather as the engine lights the world for them.
    static func atmosphere(_ a: Atmosphere) -> String {
        let sun = a.sun.direction, moon = a.moon.direction, key = a.keyLight
        let json: [String: Any] = [
            "hour": a.hour, "sun": [sun.x, sun.y, sun.z], "moon": [moon.x, moon.y, moon.z], "keyStrength": key.strength,
            "keyIsMoon": key.isMoon, "daylight": a.daylight, "lights": a.lights, "clouds": a.weather.clouds, "fog": a.weather.fog,
            "rain": a.weather.rain, "wetness": a.wetness, "windSpeed": a.weather.windSpeed, "windFrom": a.weather.windFrom
        ]
        return (try? JSONSerialization.data(withJSONObject: json, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

extension RiderLook.Build {
    /// Matches make_rider.py's SIZES: inseam over the climber's (89 cm hip to ankle) puts the woman and sprinter on 54s
    /// and the rouleur on a 59.
    var frameScale: Float {
        switch self {
        case .climber: 1
        case .rouleur: 1.05
        case .woman: 0.96
        case .sprinter: 0.965
        }
    }
}
