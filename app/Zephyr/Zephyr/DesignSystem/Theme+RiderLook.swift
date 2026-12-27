// DesignSystem/Theme+RiderLook.swift
// Zephyr
//
// The Garage's paints: what each of a RiderLook's choices looks like, from the asset catalog like every other color.

import SwiftUI
import ZephyrKit

extension Theme.World {
    // swiftlint:disable:next cyclomatic_complexity
    static func kit(_ paint: RiderLook.Paint) -> Color {
        switch paint {
        case .salmon: Color(.worldKitSalmon)
        case .lilac: Color(.worldKitLilac)
        case .mint: Color(.worldKitMint)
        case .sky: Color(.worldKitSky)
        case .sand: Color(.worldKitSand)
        case .navy: Color(.worldKitNavy)
        case .white: Color(.worldHelmet)
        case .black: Color(.worldBibs)
        case .red: Color(.worldFrame)
        case .yellow: Color(.worldKitYellow)
        case .green: Color(.worldKitGreen)
        case .orange: Color(.worldKitOrange)
        }
    }

    static func skin(_ skin: RiderLook.Skin) -> Color {
        switch skin {
        case .fair: Color(.worldSkinFair)
        case .light: Color(.worldSkin)
        case .olive: Color(.worldSkinOlive)
        case .tan: Color(.worldSkinTan)
        case .deep: Color(.worldSkinDeep)
        }
    }

    static func hair(_ hair: RiderLook.Hair) -> Color {
        switch hair {
        case .black: Color(.worldHairBlack)
        case .darkBrown: Color(.worldHairDarkBrown)
        case .brown: Color(.worldHairBrown)
        case .auburn: Color(.worldHairAuburn)
        case .blond: Color(.worldHairBlond)
        case .grey: Color(.worldHairGrey)
        }
    }

    static func lens(_ lens: RiderLook.Lens) -> Color {
        switch lens {
        case .smoke: Color(.worldLensSmoke)
        case .blue: Color(.worldLensBlue)
        case .fire: Color(.worldLensFire)
        case .gold: Color(.worldLensGold)
        case .violet: Color(.worldLensViolet)
        }
    }
}

#Preview("Garage paints") {
    let rows: [(String, [Color])] = [
        ("Paints", RiderLook.Paint.allCases.map(Theme.World.kit)), ("Skin", RiderLook.Skin.allCases.map(Theme.World.skin)),
        ("Hair", RiderLook.Hair.allCases.map(Theme.World.hair)), ("Lens", RiderLook.Lens.allCases.map(Theme.World.lens))
    ]
    VStack(alignment: .leading) {
        ForEach(rows, id: \.0) { name, colors in
            HStack {
                Text(name).font(.caption).frame(width: 50, alignment: .leading)
                ForEach(colors.indices, id: \.self) { Circle().fill(colors[$0]).frame(width: 24, height: 24) }
            }
        }
    }
    .padding()
}
