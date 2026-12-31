// Ride/Lobby/RouteTable/LobbyRouteTable.swift
// Zephyr
//
// The free ride tile's table beside the route cards: every route with distance, climbing, difficulty, estimated time
// and a tick once ridden, sorted by a column header and filtered by world and by done. A row selects for Ride.

import SwiftUI
import ZephyrKit

struct LobbyRouteTable: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel
    /// The style and surface chips over the table.
    let filter: RouteFilter
    @State private var query = RouteTableQuery()
    @State private var rows: [RouteTableRow] = []
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shown = query.apply(rows.filter { filter.matches($0.route) })
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            filters
            VStack(spacing: 0) {
                if !typeSize.isAccessibilitySize { header }
                ForEach(shown) { row in
                    Divider()
                    RouteTableRowView(row: row, selected: model.isSelected(.route(row.route)), compact: typeSize.isAccessibilitySize) {
                        model.select(.route(row.route))
                    }
                }
                if shown.isEmpty {
                    Text("No routes match these filters.").font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity).padding(Theme.Spacing.lg)
                }
            }
            .panel()
        }
        .task(id: app.training.ftp) { rows = app.routeTableRows() }
        .onChange(of: app.importedRoutes.routes.count) { rows = app.routeTableRows() }
    }

    private var filters: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Picker("World", selection: $query.world) {
                Text("Every world").tag(RouteWorld?.none)
                ForEach(RouteWorld.allCases) { Text($0.title).tag(RouteWorld?.some($0)) }
            }
            .accessibilityLabel("World or island")
            Picker("Done", selection: $query.done) {
                ForEach(RouteDoneFilter.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityLabel("Routes done or not done")
            Spacer(minLength: 0)
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            Color.clear.frame(width: RouteTableRowView.tickWidth).accessibilityHidden(true)
            sortButton(.name).frame(maxWidth: .infinity, alignment: .leading)
            sortButton(.distance).frame(width: RouteTableRowView.figureWidth, alignment: .trailing)
            sortButton(.climbing).frame(width: RouteTableRowView.figureWidth, alignment: .trailing)
            Text("Difficulty").frame(width: RouteTableRowView.difficultyWidth, alignment: .leading)
            sortButton(.time).frame(width: RouteTableRowView.figureWidth, alignment: .trailing)
            Color.clear.frame(width: RouteTableRowView.infoWidth).accessibilityHidden(true)
        }
        .font(.sectionLabel)
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private func sortButton(_ column: RouteSortColumn) -> some View {
        let sorted = query.sort == column
        return Button { query.sort(by: column) } label: {
            HStack(spacing: 2) {
                Text(column == .time ? "Est. time" : column.title)
                if sorted { Image(systemName: query.ascending ? "chevron.up" : "chevron.down").imageScale(.small) }
            }
            .foregroundStyle(sorted ? Theme.textPrimary : Theme.textSecondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(column.title.lowercased())")
        .accessibilityValue(sorted ? (query.ascending ? "ascending" : "descending") : "")
    }
}

/// One route's line; under accessibility sizes the figures wrap under its name.
struct RouteTableRowView: View {
    let row: RouteTableRow
    let selected: Bool
    var compact = false
    let select: () -> Void

    static let tickWidth: CGFloat = 20
    static let figureWidth: CGFloat = 76
    static let difficultyWidth: CGFloat = 76
    static let infoWidth: CGFloat = 24

    var body: some View {
        Button(action: select) {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        HStack { tick; name }
                        Text("\(Format.km(row.lengthM)) · \(Int(row.gainM)) m · \(Format.minutes(row.minutes))")
                            .font(.monoCaption).foregroundStyle(Theme.textSecondary)
                        RouteDifficultyDots(level: row.difficulty)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: Theme.Spacing.md) {
                        tick.frame(width: Self.tickWidth)
                        name.frame(maxWidth: .infinity, alignment: .leading)
                        figure(Format.km(row.lengthM))
                        figure("\(Int(row.gainM)) m")
                        RouteDifficultyDots(level: row.difficulty).frame(width: Self.difficultyWidth, alignment: .leading)
                        figure(Format.minutes(row.minutes))
                        Color.clear.frame(width: Self.infoWidth)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .background(selected ? Theme.accentFill : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            NavigationLink { RouteDetailView(route: row.route) } label: {
                Image(systemName: "info.circle").foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .padding(.trailing, Theme.Spacing.md)
            .accessibilityLabel("\(row.name) details")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.name), \(row.world.title), \(Format.km(row.lengthM)), \(Int(row.gainM)) metres climbing, "
            + "difficulty \(row.difficulty) of 5, about \(Format.minutes(row.minutes))\(row.done ? ", done" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var tick: some View {
        if row.done {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success).accessibilityLabel("Done")
        } else {
            Image(systemName: "circle").foregroundStyle(Theme.border).accessibilityHidden(true)
        }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(row.name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(compact ? nil : 1)
            Text(row.world.title).font(.caption2).foregroundStyle(Theme.textSecondary)
        }
    }

    private func figure(_ text: String) -> some View {
        Text(text).font(.monoCaption).foregroundStyle(Theme.textPrimary).frame(width: Self.figureWidth, alignment: .trailing)
    }
}

/// Difficulty as five dots, the first `level` filled.
struct RouteDifficultyDots: View {
    let level: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { k in
                Circle().fill(k <= level ? Theme.accent : Theme.subtleFill).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Difficulty \(level) of 5")
    }
}

#Preview("Lobby route table") {
    let app = AppSession.preview()
    let model = LobbyModel(app: app)
    model.pick(.freeRide)
    return NavigationStack { ScrollView { LobbyRouteTable(model: model, filter: .all).padding() } }
        .environment(app)
        .frame(width: 900, height: 800)
        .background(Theme.background)
}

#Preview("Lobby route table, large type") {
    let app = AppSession.preview()
    return NavigationStack { ScrollView { LobbyRouteTable(model: LobbyModel(app: app), filter: .all).padding() } }
        .environment(app)
        .environment(\.dynamicTypeSize, .accessibility2)
        .frame(width: 600, height: 800)
        .background(Theme.background)
}
