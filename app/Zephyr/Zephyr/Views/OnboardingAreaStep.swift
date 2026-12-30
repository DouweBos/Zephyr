// Views/OnboardingAreaStep.swift
// Zephyr
//
// Onboarding's "Where you ride": a town found by name through the backend, or this device's location, kept to about
// 11 km, where Today's weather swaps read the forecast. Optional, as on the web.

import SwiftUI
import ZephyrKit

struct OnboardingAreaStep: View {
    @Environment(AppSession.self) private var app
    @Binding var area: TrainingArea?
    @State private var query = ""
    @State private var places: [PlaceMatch]?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Where do you ride?").font(.pageTitle)
            Text("Zephyr swaps a ride indoors or to a better day when the forecast there turns. It keeps only the area, "
                 + "to about 10 km, never your address.")
                .foregroundStyle(Theme.textSecondary)
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Label(area.map(Self.line) ?? "Not set: you can add it later in Settings.", systemImage: "mappin.and.ellipse")
                .foregroundStyle(area == nil ? Theme.textSecondary : Theme.textPrimary)
            HStack {
                TextField("Town or region", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                    .accessibilityLabel("Search for a town or region")
                Button { Task { await search() } } label: { Label("Search", systemImage: "magnifyingglass") }
                    .disabled(query.trimmingCharacters(in: .whitespaces).count < 2 || busy)
            }
            if let places {
                if places.isEmpty {
                    Text("No place by that name.").font(.caption).foregroundStyle(Theme.textSecondary)
                }
                ForEach(places) { place in
                    Button { choose(place.area) } label: {
                        Label(place.line, systemImage: "mappin").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ride around \(place.line)")
                }
            }
            if busy {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await locate() } } label: { Label("Use my location", systemImage: "location") }
                    .buttonStyle(.bordered)
            }
        }
        .card()
    }

    static func line(_ area: TrainingArea) -> String {
        area.name.map { "Around \($0)" } ?? "Around your location"
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return }
        busy = true
        places = await app.training.places(named: trimmed)
        busy = false
    }

    private func locate() async {
        busy = true
        if let found = await app.location.currentArea() {
            choose(found)
        } else {
            app.show("Couldn't get your location. Search for a place instead.")
        }
        busy = false
    }

    private func choose(_ chosen: TrainingArea) {
        Haptics.play(.tap)
        area = chosen
        places = nil
        query = ""
    }
}

#Preview("Onboarding, where you ride") {
    @Previewable @State var area: TrainingArea? = TrainingArea(latitude: 52.09, longitude: 5.12, name: "Utrecht")
    ScrollView { VStack(alignment: .leading, spacing: Theme.Spacing.lg) { OnboardingAreaStep(area: $area) }.padding() }
        .environment(AppSession.preview(onboarded: false))
}
