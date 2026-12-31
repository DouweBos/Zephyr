// Components/StarRating.swift
// Zephyr
//
// One to five stars in half stars, as the Garage rates a frame's or wheelset's aero and weight.

import SwiftUI

struct StarRating: View {
    let title: String
    /// 0–5 in halves, as the server answers it.
    let stars: Double

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 48, alignment: .leading)
            HStack(spacing: 1) {
                ForEach(0..<5, id: \.self) { k in
                    Image(systemName: symbol(k))
                        .font(.caption2)
                        .foregroundStyle(Double(k) < stars ? Theme.accent : Theme.border)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(stars.formatted()) of 5 stars")
    }

    private func symbol(_ k: Int) -> String {
        let filled = stars - Double(k)
        return filled >= 1 ? "star.fill" : filled >= 0.5 ? "star.leadinghalf.filled" : "star"
    }
}

#Preview("Star rating") {
    VStack(alignment: .leading) {
        StarRating(title: "Aero", stars: 4)
        StarRating(title: "Weight", stars: 1.5)
        StarRating(title: "Aero", stars: 5)
    }
    .padding()
}
