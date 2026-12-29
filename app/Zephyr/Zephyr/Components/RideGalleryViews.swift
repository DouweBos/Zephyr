// Components/RideGalleryViews.swift
// Zephyr
//
// The ride gallery in the summary: a strip of its stills with what each was, one opening full size to share or show in
// Finder; and the companion's strip of the thumbnails the Mac sends.

import ImageIO
import SwiftUI
import ZephyrKit
#if os(macOS)
import AppKit
#endif

/// The summary's strip of stills; tapping one opens it full size.
struct RideGalleryStrip: View {
    let stills: [RideStill]
    @State private var open: RideStill?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Gallery").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(stills) { still in
                        Button { open = still } label: {
                            RideStillTile(image: still.thumbnail, kind: still.moment.kind, caption: still.moment.caption, width: 150)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(still.moment.caption)
                        .accessibilityHint("Opens the still full size")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $open) { still in RideStillViewer(still: still) { open = nil } }
    }
}

/// A still's thumbnail with its moment under it.
struct RideStillTile: View {
    let image: CGImage?
    let kind: RideMoment.Kind
    let caption: String
    var width: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(16 / 9, contentMode: .fill)
                } else {
                    Theme.subtleFill.overlay { Image(systemName: kind.symbol).foregroundStyle(Theme.textSecondary) }
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            Label(caption, systemImage: kind.symbol)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One still full size, with its moment, Share (to Photos, Messages, Mail…) and, on the Mac, Show in Finder.
struct RideStillViewer: View {
    let still: RideStill
    let close: () -> Void
    @State private var image: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .accessibilityLabel(still.moment.caption)
            HStack(spacing: Theme.Spacing.md) {
                Label(still.moment.caption, systemImage: still.moment.kind.symbol)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                ShareLink(item: still.file, preview: SharePreview(still.moment.caption)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                #if os(macOS)
                Button { NSWorkspace.shared.activateFileViewerSelecting([still.file]) } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                #endif
                Button("Done", action: close).buttonStyle(.borderedProminent)
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(minWidth: 640, idealWidth: 960)
        .task { image = RideGallery.image(at: still.file) }
    }
}

/// The companion's strip of the Mac's thumbnails.
struct CompanionGalleryStrip: View {
    let stills: [RideRemoteStatus.Still]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Gallery").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(Array(stills.enumerated()), id: \.offset) { _, still in
                        RideStillTile(image: Self.image(still.jpeg), kind: still.kind, caption: still.caption, width: 120)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    static func image(_ jpeg: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

#Preview("Ride gallery strip") {
    RideGalleryStrip(stills: RideGalleryPreview.stills)
        .padding()
        .frame(width: 720)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}

#Preview("Companion gallery") {
    CompanionGalleryStrip(stills: RideGalleryPreview.stills.map {
        RideRemoteStatus.Still(kind: $0.moment.kind, caption: $0.moment.caption, jpeg: Data())
    })
    .padding()
    .card()
    .padding()
    .background(Theme.background)
}

/// Stills without pictures, for previews.
enum RideGalleryPreview {
    static let stills: [RideStill] = [
        (RideMoment.Kind.scenic, "Seven Mills"), (.summit, "Beacon Hill"), (.sprint, "Havenmouth Sprint"), (.manual, "Your shot at 41:12")
    ].enumerated().map { k, item in
        RideStill(id: UInt32(k + 1), moment: RideMoment(kind: item.0, caption: item.1, second: k * 600, distance: Double(k) * 5000),
                  file: URL(fileURLWithPath: "/dev/null"))
    }
}
