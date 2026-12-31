// Ride/RustWorld/RiderKits.swift
// Zephyr
//
// The riders' kits handed to the ride engine (ride_engine_dress): you in your Garage look, the bunch in the theme's
// curated kits, each their own design and bike, and the pacers in their signature yoke on a white bike. Only colours:
// the engine paints Zephyr World's bodies and bikes with them.

import Foundation
import SwiftUI
import ZephyrKit

enum RiderKits {
    /// The most riders the worlds draw round you (`ride_engine_drawn_riders`); the last six are the pacers.
    static let bots = Pacer.drawnRiders
    static let pacers = 6

    /// You (index 0) and every rider the worlds draw, the pacers last in their own kits.
    static func all(look: RiderLook?) -> String {
        var kits = [you(look)]
        for k in 0..<bots {
            let pacer = k - (bots - pacers)
            kits.append(pacer >= 0 ? kit(index: k + 1, look: .pacer(pacer)) : bot(k))
        }
        return encode(kits)
    }

    /// Only you, for the Garage's stage.
    static func you(look: RiderLook) -> String { encode([you(look)]) }

    private static func you(_ look: RiderLook?) -> [String: Any] {
        look.map { kit(index: 0, look: $0) } ?? kit(index: 0, build: .climber, jersey: Theme.World.jersey)
    }

    /// The world's rider in slot `k`: their own curated kit and bike (`RiderLook.worldKit`).
    private static func bot(_ k: Int) -> [String: Any] {
        kit(index: k + 1, look: .worldKit(k))
    }

    private static func kit(index: Int, look: RiderLook) -> [String: Any] {
        var kit = kit(index: index, build: look.build, jersey: Theme.World.kit(look.jersey), accent: Theme.World.kit(look.accent),
                      skin: Theme.World.skin(look.skin), hair: Theme.World.hair(look.hair), frame: Theme.World.kit(look.frame),
                      helmet: Theme.World.kit(look.helmet), lens: Theme.World.lens(look.lens), socks: Theme.World.kit(look.socks),
                      shoes: Theme.World.kit(look.shoes))
        kit["look"] = [
            "design": look.design.rawValue, "sponsor": look.sponsor.rawValue, "helmet": rgb(Theme.World.kit(look.helmet)),
            "lens": rgb(Theme.World.lens(look.lens)), "hair": rgb(Theme.World.hair(look.hair)), "fade": rgb(Theme.World.kit(look.fade)),
            "rims": look.rims.millimetres, "tanWalls": look.tanWalls, "hairStyle": look.wornHairStyle.rawValue,
            "frameModel": look.frameModel
        ] as [String: Any]
        if let gloves = look.gloves { kit["gloves"] = rgb(Theme.World.kit(gloves)) }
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
