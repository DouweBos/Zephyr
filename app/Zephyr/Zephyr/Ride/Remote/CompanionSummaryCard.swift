// Ride/Remote/CompanionSummaryCard.swift
// Zephyr
//
// The finished ride on the companion, as the Mac's summary has it: saved with its numbers and what the plan made of
// it, or too short to keep. Also the quiet line while the link to the Mac comes back.

import SwiftUI
import ZephyrKit

struct CompanionSummaryCard: View {
    let summary: RideRemoteStatus.Summary
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.companionHost) private var host

    private var heading: String {
        guard summary.isSaved else { return "Ride not saved" }
        return summary.awaitsSave == true ? "Ride finished" : "Ride saved"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(heading).font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            if summary.isSaved {
                if let title = summary.title { Text(title).font(.rowTitle).foregroundStyle(Theme.textSecondary) }
                if summary.awaitsSave == true {
                    Label("Waiting for Save on the \(host)", systemImage: host == "Mac" ? "desktopcomputer" : "ipad.landscape")
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 3)
                LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.md) {
                    MetricTile(label: "Time", value: Format.clock(summary.durationSec))
                    MetricTile(label: "Distance", value: Format.km(summary.distanceM))
                    MetricTile(label: "Climbed", value: "\(Int(summary.climbedM)) m")
                    MetricTile(label: "Load", value: Format.tss(summary.tss ?? 0))
                    MetricTile(label: "NP", value: Format.watts(summary.normalizedPower))
                }
                if let planLine = summary.planLine {
                    Label(planLine, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.success)
                }
                if let week = summary.weekLine {
                    Label(week, systemImage: "calendar").font(.subheadline).foregroundStyle(Theme.textPrimary)
                }
                if let form = summary.formLine {
                    Label(form, systemImage: "heart.text.square").font(.subheadline).foregroundStyle(Theme.textPrimary)
                        .accessibilityLabel("Form \(form.replacingOccurrences(of: "→", with: "to"))")
                }
                if let result = summary.eventResult { EventResultCard(result: result) }
                if let gallery = summary.gallery, !gallery.isEmpty { CompanionGalleryStrip(stills: gallery) }
            } else {
                Text("Rides shorter than a minute aren't kept.").foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Under the power while the link has dropped: the numbers are the last the Mac sent.
struct CompanionReconnecting: View {
    var macName: String?

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ProgressView().controlSize(.small)
            Text("Reconnecting to \(macName ?? "the Mac")").font(.caption).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(Theme.subtleFill, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Who rides on a Mac shared by several riders, and why this phone only watches: another account, or another phone
/// connected first and drives the ride.
struct CompanionRiderLine: View {
    let name: String?
    let isWatchOnly: Bool
    var anotherPhoneDrives = false

    private var text: String {
        if anotherPhoneDrives { return "Another phone is driving this ride, so you can watch but not control it." }
        let name = name ?? "Someone"
        return isWatchOnly ? "\(name) is riding. You're signed in as someone else, so you can watch but not control it." : "\(name) is riding"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: isWatchOnly ? "eye" : "person.fill").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(Theme.subtleFill, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Companion summary") {
    VStack(spacing: Theme.Spacing.lg) {
        CompanionSummaryCard(summary: .init(isSaved: true, durationSec: 3_720, distanceM: 34_200, climbedM: 410, tss: 71,
                                            normalizedPower: 214,
                                            planLine: "Threshold 3×10 is done in your plan; the ride counts toward your fitness."))
        CompanionSummaryCard(summary: .init(isSaved: true, durationSec: 1_460, distanceM: 12_600, climbedM: 60, tss: 41,
                                            normalizedPower: 262, eventResult: RideRemoteStatus.EventStatus.resultPreview))
        CompanionSummaryCard(summary: .init(isSaved: false))
        CompanionReconnecting(macName: "Douwe's MacBook Pro")
    }
    .padding()
    .background(Theme.background)
}

#Preview("Companion summary, waiting to save") {
    var summary = RideRemoteStatus.Summary(isSaved: true, durationSec: 3_720, distanceM: 31_400, climbedM: 210, tss: 88, normalizedPower: 236)
    summary.awaitsSave = true
    summary.title = "Polder Loop in Aeolia"
    summary.weekLine = "230 of 300 TSS this week · 3 weeks on plan"
    summary.formLine = "Fresh → Neutral"
    return ScrollView { CompanionSummaryCard(summary: summary).padding() }
        .background(Theme.background)
}
