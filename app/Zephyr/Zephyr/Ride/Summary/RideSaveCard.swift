// Ride/Summary/RideSaveCard.swift
// Zephyr
//
// The summary's save step for a finished Zephyr ride: its title, Public or Private, which stills to keep, and Save or
// Discard. Save is one click with the defaults; Discard asks first.

import SwiftUI
import ZephyrKit

struct RideSaveCard: View {
    @Bindable var save: RideSaveModel
    let stills: [RideStill]
    let onSave: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Save your ride").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) { titleField; visibilityPicker.frame(width: 200) }
                VStack(alignment: .leading, spacing: Theme.Spacing.md) { titleField; visibilityPicker }
            }
            if !stills.isEmpty { stillsPicker }
            HStack(spacing: Theme.Spacing.md) {
                Button(action: onSave) { Label("Save", systemImage: "icloud.and.arrow.up") }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityHint("Saves the ride to Zephyr and uploads it")
                Button("Discard", role: .destructive) { save.askToDiscard() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                Spacer(minLength: 0)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .confirmationDialog("Discard this ride?", isPresented: $save.confirmsDiscard) {
            Button("Discard ride", role: .destructive, action: onDiscard)
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("It won't be saved or count toward your plan.")
        }
    }

    private var titleField: some View {
        TextField("Title", text: Binding(get: { save.title }, set: { save.setTitle($0) }), prompt: Text(save.defaultTitle))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Ride title")
            .onSubmit(onSave)
    }

    private var visibilityPicker: some View {
        Picker("Who sees it", selection: Binding(get: { save.visibility }, set: { save.setVisibility($0) })) {
            ForEach(ActivityVisibility.allCases, id: \.self) { visibility in
                Label(visibility.title, systemImage: visibility == .public ? "globe" : "lock.fill").tag(visibility)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Who sees the ride")
    }

    private var stillsPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Photos to keep (\(stills.filter(save.keeps).count) of \(stills.count))")
                .font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(stills) { still in stillToggle(still) }
                }
            }
        }
    }

    private func stillToggle(_ still: RideStill) -> some View {
        let kept = save.keeps(still)
        return Button { save.toggle(still) } label: {
            RideStillTile(image: still.thumbnail, kind: still.moment.kind, caption: still.moment.caption, width: 120)
                .opacity(kept ? 1 : 0.45)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: kept ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(kept ? Theme.accent : Theme.textSecondary)
                        .background(Circle().fill(Theme.surface))
                        .padding(Theme.Spacing.xs)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(still.moment.caption)
        .accessibilityValue(kept ? "Kept" : "Not kept")
        .accessibilityHint("Keeps or drops this photo")
    }
}

#Preview("Ride save") {
    let activity = Activity(id: "zephyr-preview", source: .zephyr, name: "Ride", sport: .virtualRide, startDate: .now, durationSec: 3_600)
    let save = RideSaveModel(activity: activity, fit: nil, defaultTitle: "Polder Loop in Aeolia")
    return RideSaveCard(save: save, stills: RideGalleryPreview.stills, onSave: {}, onDiscard: {})
        .padding()
        .frame(width: 820)
        .background(Theme.surface)
}
