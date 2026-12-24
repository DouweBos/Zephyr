// DesignSystem/Theme+World.swift
// Zephyr
//
// Zephyr Ride's world palette: the land, road, buildings and rider, from the asset catalog like every other color.

import SwiftUI

extension Theme {
    enum World {
        static let sky = Color(.worldSky)
        static let jersey = Color(.worldJersey)
        static let skin = Color(.worldSkin)

        // swiftlint:disable:next cyclomatic_complexity
        static func color(_ surface: WorldSurface) -> Color {
            switch surface {
            case .grass: Color(.worldGrass)
            case .grassDry: Color(.worldGrassDry)
            case .road: Color(.worldRoad)
            case .roadLine: Color(.worldRoadLine)
            case .sand: Color(.worldSand)
            case .rock: Color(.worldRock)
            case .snow: Color(.worldSnow)
            case .trunk: Color(.worldTrunk)
            case .foliage: Color(.worldFoliage)
            case .conifer: Color(.worldConifer)
            case .roof: Color(.worldRoof)
            case .wall: Color(.worldWall)
            case .water: Color(.worldWater)
            }
        }
    }
}

#Preview("World palette") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))]) {
            ForEach(Array(WorldSurface.allCases.enumerated()), id: \.offset) { _, surface in
                RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(Theme.World.color(surface)).frame(height: 50)
                    .overlay(Text(String(describing: surface)).font(.caption).foregroundStyle(Theme.textPrimary))
            }
        }
        .padding()
    }
}
