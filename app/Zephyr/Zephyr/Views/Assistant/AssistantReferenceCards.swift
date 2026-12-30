// Views/Assistant/AssistantReferenceCards.swift
// Zephyr
//
// Rich cards for what an answer links to, as Atrium shows pages and threads: a session or workout with its profile and
// TSS, a ride with its stats, a route with its climbing. Each opens where it lives in Zephyr.

import SwiftUI
import ZephyrKit

/// The cards for an answer's links, once each and at most four, under the text.
struct AssistantReferenceCards: View {
    @Environment(AppSession.self) private var app
    let text: String
    /// Where a card opens; nil opens it in Zephyr as a link would.
    var open: ((ZephyrLink) -> Void)?

    var body: some View {
        let links = ZephyrLink.extract(from: text).filter { if case .screen = $0 { false } else { true } }.prefix(4)
        if !links.isEmpty {
            VStack(spacing: Theme.Spacing.sm) {
                ForEach(Array(links), id: \.self) { link in
                    AssistantReferenceCard(link: link, open: open)
                }
            }
        }
    }
}

struct AssistantReferenceCard: View {
    @Environment(AppSession.self) private var app
    let link: ZephyrLink
    var open: ((ZephyrLink) -> Void)?

    var body: some View {
        if let content = content {
            Button { open.map { $0(link) } ?? app.open(link) } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: content.symbol).foregroundStyle(content.tint).frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(content.title).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            Text(content.subtitle).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        }
                        Spacer(minLength: Theme.Spacing.sm)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                    }
                    if !content.stats.isEmpty {
                        HStack(spacing: Theme.Spacing.md) {
                            ForEach(content.stats, id: \.self) { Text($0).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                        }
                    }
                    content.graphic
                }
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.border, lineWidth: 0.5))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(content.title), \(content.subtitle)")
            .accessibilityHint("Opens it in Zephyr")
        }
    }

    private struct Content {
        var symbol: String
        var tint: Color
        var title: String
        var subtitle: String
        var stats: [String]
        var graphic: AnyView?
    }

    private var content: Content? {
        switch link {
        case .session(let id):
            guard let session = app.training.session(id: id) else { return nil }
            let template = WorkoutLibrary.template(id: session.kind.templateID)
            return Content(symbol: session.kind.isRide ? "figure.outdoor.cycle" : "figure.strengthtraining.traditional",
                           tint: template.map { Theme.category($0.category) } ?? Theme.info,
                           title: SessionReview.name(of: session),
                           subtitle: "\(Format.relativeDay(session.date, now: app.training.now())) · \(session.status.rawValue.capitalized)",
                           stats: [Format.minutes(session.durationMinutes), Format.tss(session.plannedTSS)] + (session.isKey ? ["Key"] : []),
                           graphic: template.map { AnyView(WorkoutProfileView(steps: $0.steps, height: 36)) })
        case .workout(let id):
            guard let template = WorkoutLibrary.template(id: id) else { return nil }
            return Content(symbol: "figure.indoor.cycle", tint: Theme.category(template.category), title: template.name,
                           subtitle: template.category.title,
                           stats: [Format.minutes(template.durationMinutes(for: .indoor)), Format.tss(template.tss(for: .indoor))],
                           graphic: AnyView(WorkoutProfileView(steps: template.steps, height: 36)))
        case .activity(let id):
            guard let activity = app.training.activities.first(where: { $0.id == id }) else { return nil }
            var stats = [Format.minutes(activity.durationSec / 60), Format.tss(activity.tss ?? 0)]
            if let normalized = activity.normalizedPower {
                stats.append("\(Int(normalized)) W NP")
            } else if let average = activity.avgPower {
                stats.append("\(Int(average)) W")
            }
            if let km = activity.distanceM { stats.append(String(format: "%.1f km", km / 1000)) }
            return Content(symbol: "bicycle", tint: Theme.accent, title: activity.name,
                           subtitle: "\(activity.startDate.formatted(.dateTime.weekday().day().month())) · \(activity.source.title)",
                           stats: stats, graphic: nil)
        case .route(let id):
            guard let route = EngineRoutes.route(id: id) else { return nil }
            return Content(symbol: "map", tint: Theme.accent, title: route.name, subtitle: route.style.title,
                           stats: [String(format: "%.1f km", route.lengthM / 1000), "\(Int(route.gainM)) m up"],
                           graphic: AnyView(ElevationProfileView(route: route, height: 36, showsClimbs: false)))
        case .screen:
            return nil
        }
    }
}

/// A workout, ride or route opened from a card or link, over the screen.
struct OpenedLinkSheet: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    let link: ZephyrLink

    var body: some View {
        NavigationStack {
            Group {
                switch link {
                case .workout(let id):
                    if let template = WorkoutLibrary.template(id: id) { WorkoutTemplateDetail(template: template) }
                case .route(let id):
                    if let route = EngineRoutes.route(id: id) { RouteDetailView(route: route) }
                case .activity(let id):
                    if let activity = app.training.activities.first(where: { $0.id == id }) {
                        ScrollView { AssistantReferenceCard(link: link).padding(Theme.Spacing.lg) }
                            .navigationTitle(activity.name)
                    }
                default: EmptyView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 620, minHeight: 480, idealHeight: 680)
        #endif
    }
}

#Preview("Reference cards") {
    let app = AppSession.preview()
    let session = app.training.currentWeek?.sessions.first { $0.kind.isRide }
    let workout = WorkoutLibrary.all.first
    let activity = app.training.activities.max { $0.startDate < $1.startDate }
    let text = [session.map { "[s](zephyr://session/\($0.id))" }, workout.map { "[w](zephyr://workout/\($0.id))" },
                activity.map { "[a](zephyr://activity/\($0.id))" }, "[r](zephyr://route/alpe-dhuez)"].compactMap { $0 }.joined(separator: " ")
    ScrollView { AssistantReferenceCards(text: text).padding() }
        .environment(app)
        .frame(width: 400, height: 560)
        .background(Theme.background)
}
