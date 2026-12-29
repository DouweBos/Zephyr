// Views/Assistant/MentionPicker.swift
// Zephyr
//
// The list `@` opens above the composer: sessions, workouts, rides and routes matching what's typed after it.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct MentionPicker: View {
    let candidates: [AssistantMention]
    let pick: (AssistantMention) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if candidates.isEmpty {
                Text("Nothing matches.").font(.caption).foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md).padding(.vertical, Theme.Spacing.sm)
            }
            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, mention in
                Button { pick(mention) } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: Self.symbol(mention.zephyrLink)).frame(width: 18).foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                        Text(mention.title).font(.callout).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Spacer(minLength: Theme.Spacing.sm)
                        if let detail = mention.detail {
                            Text(detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 6)
                    .background(index == 0 ? Theme.selectionFill : .clear)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mention \(mention.title)")
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.border, lineWidth: 0.5))
    }

    static func symbol(_ link: ZephyrLink?) -> String {
        switch link {
        case .session: "calendar"
        case .workout: "figure.indoor.cycle"
        case .activity: "bicycle"
        case .route: "map"
        default: "at"
        }
    }
}

#Preview("Mention picker") {
    let app = AppSession.preview()
    MentionPicker(candidates: AssistantMentionSearch.candidates(for: "s", in: app)) { _ in }
        .frame(width: 380)
        .padding()
        .background(Theme.background)
}
#endif
