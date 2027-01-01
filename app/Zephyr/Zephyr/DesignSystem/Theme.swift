// DesignSystem/Theme.swift
// Zephyr
//
// Every color the UI uses. Values live in the asset catalog with light and dark variants.

import SwiftUI
import ZephyrKit

enum Theme {
    static let background = Color(.background)
    static let surface = Color(.surface)
    static let surfaceRaised = Color(.surfaceRaised)
    static let border = Color(.border)
    static let textPrimary = Color(.textPrimary)
    static let textSecondary = Color(.textSecondary)
    /// The asset itself, not `Color.accentColor`, which on macOS follows the system accent.
    static let accent = Color(.accent)
    static let onAccent = Color(.onAccent)
    static let success = Color(.success)
    static let warning = Color(.warning)
    static let danger = Color(.danger)
    static let info = Color(.info)
    static let fatigue = Color(.chartFatigue)
    static let form = Color(.chartForm)
    /// Strava's orange, only for "View on Strava" as its brand guidelines ask.
    static let strava = Color(.stravaOrange)

    static let selectionFill = accent.opacity(0.14)
    static let accentFill = accent.opacity(0.10)
    static let subtleFill = textSecondary.opacity(0.10)
    static let warningFill = warning.opacity(0.13)
    static let dangerFill = danger.opacity(0.11)
    static let successFill = success.opacity(0.11)

    private static let zones: [Color] = [
        Color(.zone1), Color(.zone2), Color(.zone3), Color(.zone4), Color(.zone5), Color(.zone6), Color(.zone7)
    ]

    /// Power zone color for a fraction of FTP.
    static func zone(_ fraction: Double) -> Color {
        zones[PowerZones.zone(forFraction: fraction).index - 1]
    }

    static func zone(index: Int) -> Color { zones[max(0, min(index - 1, zones.count - 1))] }

    static func category(_ category: WorkoutCategory) -> Color {
        switch category {
        case .recovery: zones[0]
        case .endurance: zones[1]
        case .tempo: zones[2]
        // Torque work sits at sweet spot to threshold; tests aren't a zone, so they take the neutral info color.
        case .sweetSpot, .threshold, .torque: zones[3]
        case .vo2max: zones[4]
        case .anaerobic: zones[5]
        case .sprint: zones[6]
        case .test: info
        }
    }

    enum Radius {
        static let card: CGFloat = 16
        static let tile: CGFloat = 8
        static let pill: CGFloat = 20
        static let row: CGFloat = 10
        static let glass: CGFloat = 24
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }
}

extension Font {
    static let pageTitle = Font.system(.title2, design: .rounded, weight: .semibold)
    static let cardTitle = Font.system(.headline, design: .rounded, weight: .semibold)
    static let rowTitle = Font.system(.subheadline, weight: .medium)
    static let sectionLabel = Font.system(.caption, weight: .semibold)
    /// Tabular digits rather than a code font: numbers line up without looking like a terminal.
    static let monoCaption = Font.system(.caption, weight: .medium).monospacedDigit()
    /// The big numbers: watts, fitness, time left. Data-forward, rounded, tabular.
    static let metricHero = Font.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit()
    /// The ride's power over the world: the one number read from across the room.
    static let metricDisplay = Font.system(size: 72, weight: .bold, design: .rounded).monospacedDigit()
    /// An iPad on a stand, read from the saddle a metre away: power, then the rest of the strip and the countdown.
    static let metricStand = Font.system(size: 88, weight: .bold, design: .rounded).monospacedDigit()
    static let metricStandLarge = Font.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit()
    static let metricStandCountdown = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
    static let metricLarge = Font.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit()
    static let metric = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()
    static let metricSmall = Font.system(.body, design: .rounded, weight: .semibold).monospacedDigit()
}
