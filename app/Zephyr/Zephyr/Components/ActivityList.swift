// Components/ActivityList.swift
// Zephyr
//
// Activities as rows in a panel, each opening its detail and deletable from its context menu after a confirmation.

import SwiftUI
import ZephyrKit

struct ActivityList<Footer: View>: View {
    var title: String?
    let activities: [Activity]
    let onDelete: (Activity) -> Void
    @ViewBuilder var footer: () -> Footer
    @State private var pendingDelete: Activity?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let title { SectionHeader(title: title) }
            VStack(spacing: 0) {
                ForEach(activities) { activity in
                    NavigationLink { ActivityDetailView(activityID: activity.id) } label: {
                        ActivityRow(activity: activity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the activity")
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = activity }
                    }
                    .accessibilityAction(named: "Delete") { pendingDelete = activity }
                    if activity.id != activities.last?.id { Divider().padding(.leading, 56) }
                }
            }
            .panel()
            footer()
        }
        .confirmationDialog(pendingDelete.map { "Delete \($0.name)?" } ?? "", isPresented: isConfirming, titleVisibility: .visible,
                            presenting: pendingDelete) { activity in
            Button("Delete", role: .destructive) { onDelete(activity) }
        } message: { _ in
            Text("It's removed from your history and load on all your devices. Strava, Garmin and Zwift keep their copy.")
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding { pendingDelete != nil } set: { if !$0 { pendingDelete = nil } }
    }
}

struct ActivityRow: View {
    let activity: Activity

    private var isStrength: Bool { activity.sport == .strength }
    private var subtitle: String {
        "\(activity.startDate.formatted(.dateTime.weekday().day().month())) · \(activity.source.title)"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: isStrength ? "figure.strengthtraining.traditional" : "bicycle")
                .foregroundStyle(isStrength ? Theme.info : Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.name).font(.rowTitle)
                Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.tss(activity.tss ?? 0)).font(.monoCaption)
                Text(Format.minutes(activity.durationSec / 60)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }
}

extension ActivityList where Footer == EmptyView {
    init(title: String? = nil, activities: [Activity], onDelete: @escaping (Activity) -> Void) {
        self.init(title: title, activities: activities, onDelete: onDelete) { EmptyView() }
    }
}

#Preview("Activity list") {
    let app = AppSession.preview()
    NavigationStack {
        ActivityList(title: "Recent", activities: Array(app.training.activities.suffix(4)), onDelete: { _ in })
            .padding()
            .background(Theme.background)
    }
    .environment(app)
}
