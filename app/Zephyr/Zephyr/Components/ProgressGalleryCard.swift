// Components/ProgressGalleryCard.swift
// Zephyr
//
// Progress's gallery: the stills Zephyr Ride kept from the latest rides, each opening its ride's detail.

import SwiftUI
import ZephyrKit

/// A past ride's still, for the gallery.
struct PastRideStill: Identifiable {
    let activityID: String
    let moment: RideMoment
    let file: URL
    var thumbnail: CGImage?

    var id: URL { file }

    /// The newest rides' stills that still have their activity; stills stay on the Mac, so the iPhone has none.
    static func load(from store: RideGalleryStore, activities: Set<String>, rides: Int = 6) -> [PastRideStill] {
        store.recentStills(rides: rides).filter { activities.contains($0.activityID) }.map {
            PastRideStill(activityID: $0.activityID, moment: $0.moment, file: $0.file,
                          thumbnail: RideGallery.thumbnail(of: $0.file, width: RideGallery.thumbnailWidth))
        }
    }
}

struct ProgressGalleryCard: View {
    let stills: [PastRideStill]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Gallery").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(stills) { still in
                        NavigationLink { ActivityDetailView(activityID: still.activityID) } label: {
                            RideStillTile(image: still.thumbnail, kind: still.moment.kind, caption: still.moment.caption, width: 150)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the ride")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .card()
    }
}

#Preview("Progress gallery") {
    NavigationStack {
        ProgressGalleryCard(stills: RideGalleryPreview.stills.map {
            PastRideStill(activityID: "ride", moment: $0.moment, file: URL(fileURLWithPath: "/dev/null/\($0.id)"))
        })
        .padding()
        .background(Theme.background)
    }
    .environment(AppSession.preview())
}
