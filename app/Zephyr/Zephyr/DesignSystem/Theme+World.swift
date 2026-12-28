// DesignSystem/Theme+World.swift
// Zephyr
//
// Zephyr Ride's world palette: the land, road, sky and rider, from the asset catalog like every other color. The
// world's shaders read the paints through a palette texture built from these.

import SwiftUI

/// The world's paints, in the order the shaders index them (`World.metal`'s `Paint`).
enum WorldPaint: Int, CaseIterable, Sendable {
    case grass, grassDry, field, dirt, sand, rock, snow, road, roadLine, lane, water, waterShallow, haze, foliage,
         foliageLight, conifer, brick
}

extension Theme {
    enum World {
        static let sky = Color(.worldSky)
        static let sun = Color(.worldSun)
        /// The sun near the horizon, the moon's light, the night sky and an overcast one: the built-in world's light
        /// through the day and the weather.
        static let sunLow = Color(.worldSunLow)
        static let moonlight = Color(.worldMoonlight)
        static let nightSky = Color(.worldNightSky)
        static let overcast = Color(.worldOvercast)
        /// Street lamps' sodium-warm light, a bike's white front light and its red rear light, at night.
        static let lamp = Color(.worldLamp)
        static let headlight = Color(.worldHeadlight)
        static let rearLight = Color(.worldRearLight)
        static let star = Color(.worldStar)
        static let jersey = Color(.worldJersey)
        static let skin = Color(.worldSkin)
        static let bibs = Color(.worldBibs)
        static let helmet = Color(.worldHelmet)
        static let frame = Color(.worldFrame)
        static let tyre = Color(.worldTyre)
        static let trunk = Color(.worldTrunk)
        static let roof = Color(.worldRoof)
        static let wall = Color(.worldWall)
        static let iron = Color(.worldIron)
        /// Window panes: dark, so they mirror the sky.
        static let glass = Color(.worldGlass)
        /// Segment signs and road markings: white, and the sprints' green and the climbs' red, as their arches.
        static let signWhite = Color(.worldSignWhite)
        static let sprint = Color(.worldSprintGreen)
        static let climb = Color(.worldClimbRed)
        /// Darkens the frame's edges, like a lens, to hold the eye on the road.
        static let vignette = Color(.worldVignette)
        /// Covers the ride while Zephyr World starts: the renderer's own cover's colour, so one fades into the other.
        static let cover = Color(.worldCover)
        /// Jerseys, skin tones and frames for the riders round you.
        static let kits = [Color(.worldKitSalmon), Color(.worldKitLilac), Color(.worldKitMint), Color(.worldKitSky),
                           Color(.worldKitSand), Color(.worldKitNavy)]
        static let skins = [Color(.worldSkin), Color(.worldSkinTan), Color(.worldSkinDeep)]
        static let frames = [Color(.worldFrame), Color(.worldFrameBlue), Color(.worldFrameWhite), Color(.worldTyre)]

        // swiftlint:disable:next cyclomatic_complexity
        static func paint(_ paint: WorldPaint) -> Color {
            switch paint {
            case .grass: Color(.worldGrass)
            case .grassDry: Color(.worldGrassDry)
            case .field: Color(.worldField)
            case .dirt: Color(.worldDirt)
            case .sand: Color(.worldSand)
            case .rock: Color(.worldRock)
            case .snow: Color(.worldSnow)
            case .road: Color(.worldRoad)
            case .roadLine: Color(.worldRoadLine)
            case .lane: Color(.worldLane)
            case .water: Color(.worldWater)
            case .waterShallow: Color(.worldWaterShallow)
            case .haze: Color(.worldHaze)
            case .foliage: Color(.worldFoliage)
            case .foliageLight: Color(.worldFoliageLight)
            case .conifer: Color(.worldConifer)
            case .brick: Color(.worldBrick)
            }
        }
    }
}

#Preview("World palette") {
    let kit: [(String, Color)] = [
        ("sky", Theme.World.sky), ("sun", Theme.World.sun), ("jersey", Theme.World.jersey), ("skin", Theme.World.skin),
        ("bibs", Theme.World.bibs), ("helmet", Theme.World.helmet), ("frame", Theme.World.frame),
        ("tyre", Theme.World.tyre), ("trunk", Theme.World.trunk), ("roof", Theme.World.roof), ("wall", Theme.World.wall), ("iron", Theme.World.iron)
    ]
    let swatches = WorldPaint.allCases.map { (String(describing: $0), Theme.World.paint($0)) } + kit
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))]) {
            ForEach(swatches, id: \.0) { name, color in
                RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(color).frame(height: 50)
                    .overlay(Text(name).font(.caption).foregroundStyle(Theme.textPrimary))
            }
        }
        .padding()
    }
}
