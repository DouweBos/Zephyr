// Ride/Lobby/WorkoutBrowseTiles.swift
// Zephyr
//
// The workout tile's two rows of tiles: by time (four lengths on the trainer) and by type (seven kinds of session),
// each with how many workouts it holds; a picked tile wears its colour, and picking it again clears it.

import SwiftUI
import ZephyrKit

struct WorkoutBrowseTiles: View {
    @Binding var browse: WorkoutBrowse
    let templates: [WorkoutTemplate]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("BY TIME").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.sm), count: WorkoutLength.allCases.count),
                      spacing: Theme.Spacing.sm) {
                ForEach(WorkoutLength.allCases) { length in
                    tile(Tile(title: length.title, accessibility: length.accessibilityTitle, symbol: "clock",
                              count: browse.count(length, in: templates), tint: Theme.accent), picked: browse.length == length) {
                        browse.toggle(length)
                    }
                }
            }
            Text("BY TYPE").font(.sectionLabel).foregroundStyle(Theme.textSecondary).padding(.top, Theme.Spacing.xs)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: Theme.Spacing.sm)], spacing: Theme.Spacing.sm) {
                ForEach(WorkoutType.allCases) { type in
                    tile(Tile(title: type.title, accessibility: type.title, symbol: type.category.symbol,
                              count: browse.count(type, in: templates), tint: Theme.category(type.category)), picked: browse.type == type) {
                        browse.toggle(type)
                    }
                }
            }
        }
    }

    private struct Tile {
        let title: String
        let accessibility: String
        let symbol: String
        let count: Int
        let tint: Color
    }

    private func tile(_ tile: Tile, picked: Bool, action: @escaping () -> Void) -> some View {
        let (title, accessibility, symbol, count, tint) = (tile.title, tile.accessibility, tile.symbol, tile.count, tile.tint)
        return Button { withAnimation(.snappy(duration: 0.2)) { action() } } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: symbol)
                    .font(.headline)
                    .foregroundStyle(picked ? Theme.onAccent : tint)
                    .frame(width: 30, height: 30)
                    .background(picked ? tint : Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.rowTitle).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    Text(count == 1 ? "1 workout" : "\(count) workouts").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lobbySelectable(picked)
        }
        .buttonStyle(.plain)
        .disabled(count == 0 && !picked)
        .opacity(count == 0 && !picked ? 0.5 : 1)
        .accessibilityLabel(accessibility)
        .accessibilityValue(count == 1 ? "1 workout" : "\(count) workouts")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

#Preview("Workout browse tiles") {
    @Previewable @State var browse = WorkoutBrowse(length: .to60, type: .threshold)
    ScrollView { WorkoutBrowseTiles(browse: $browse, templates: WorkoutLibrary.families).padding() }
        .frame(width: 900, height: 360)
        .background(Theme.background)
}
