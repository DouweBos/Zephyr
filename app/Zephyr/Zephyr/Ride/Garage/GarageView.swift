// Ride/Garage/GarageView.swift
// Zephyr
//
// The Garage: the rider's body, skin, hair, kit, helmet, glasses and bike for Zephyr Ride, with the rider turning on
// the ride engine's stage as they change. Each choice saves straight to the profile, which syncs. Levels unlock kits, paints,
// lenses and wheels, as the server's progression lists them; what the rider already wears stays theirs.

import SwiftUI
import ZephyrKit

struct GarageView: View {
    @Environment(AppSession.self) private var app

    private var look: RiderLook { app.training.profile.riderLook }
    private var progression: Progression { app.training.progression }

    var body: some View {
        Group {
            #if os(iOS)
            VStack(spacing: 0) {
                GaragePreview(look: look, islands: app.importedRoutes.islandFiles).frame(height: 300)
                GarageOptions(look: look, progression: progression, change: change)
            }
            #else
            HStack(spacing: 0) {
                GaragePreview(look: look, islands: app.importedRoutes.islandFiles)
                    .frame(minWidth: 320, maxWidth: .infinity)
                GarageOptions(look: look, progression: progression, change: change).frame(width: 380)
            }
            #endif
        }
        .background(Theme.background)
        .navigationTitle("Garage")
    }

    private func change(_ edit: (inout RiderLook) -> Void) {
        var new = look
        edit(&new)
        Task { await app.training.updateLook(new) }
    }
}

/// The rider on the turntable, drawn by the ride engine; where it can't draw (unit tests, no Metal), its dark stage.
struct GaragePreview: View {
    let look: RiderLook
    var islands: [Data] = []

    var body: some View {
        if RustWorld.isAvailable {
            RustGaragePreview(look: look, islands: islands)
        } else {
            Theme.World.cover
                .accessibilityElement()
                .accessibilityLabel("Your rider: \(look.build.title), \(look.jersey.title) \(look.design.title) kit, \(look.frame.title) bike")
        }
    }
}

/// Every choice, grouped as a rider gets dressed: body, kit, head, bike.
struct GarageOptions: View {
    let look: RiderLook
    /// The server's progression, whose Garage part says what's locked; nil shows everything open.
    var progression: Progression?
    let change: ((inout RiderLook) -> Void) -> Void

    var body: some View {
        Form {
            if let progression { unlocksSection(progression) }
            Section("Rider") {
                Picker("Body", selection: bind(\.build)) {
                    ForEach(RiderLook.Build.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                swatches("Skin", \.skin, Theme.World.skin, \.title)
                swatches("Hair", \.hair, Theme.World.hair, \.title)
                ChoiceCards(title: "Hair style", options: RiderLook.HairStyle.allCases, selection: hairStyle, name: \.title)
            }
            Section("Kit") {
                Picker("Design", selection: bind(\.design)) {
                    ForEach(RiderLook.KitDesign.allCases, id: \.self) { option($0.title, .design($0), worn: look.design == $0).tag($0) }
                }
                Picker("Sponsor", selection: bind(\.sponsor)) {
                    ForEach(RiderLook.Sponsor.allCases, id: \.self) { option($0.title, .sponsor($0), worn: look.sponsor == $0).tag($0) }
                }
                swatches("Jersey", \.jersey, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Accent", \.accent, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Socks", \.socks, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Shoes", \.shoes, Theme.World.kit, \.title, lock: GarageItem.paint)
            }
            Section("Helmet and glasses") {
                swatches("Helmet", \.helmet, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Lenses", \.lens, Theme.World.lens, \.title, lock: GarageItem.lens)
            }
            Section {
                swatches("Frame", \.frame, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Fade", \.fade, Theme.World.kit, \.title, lock: GarageItem.paint)
                Picker("Rims", selection: bind(\.rims)) {
                    ForEach(RiderLook.Rims.allCases, id: \.self) { option($0.title, .rims($0), worn: look.rims == $0).tag($0) }
                }
                Toggle(isOn: bind(\.tanWalls)) { option("Tan walls", .tanWalls, worn: look.tanWalls) }
                    .disabled(lockedUntil(.tanWalls) != nil && !look.tanWalls)
            } header: {
                Text("Bike")
            } footer: {
                #if os(macOS)
                Text("Looks only: bodies, bikes and wheels never change your speed or the trainer, in a workout or on the road.")
                #else
                Text("Looks only: bodies, bikes and wheels never change your speed or the trainer, in a workout or on the road. "
                    + "Rides on the Mac show the kit's design, sponsor, rims and fade; this stage the colours.")
                #endif
            }
        }
        .formStyle(.grouped)
    }

    /// The style worn, the body's own until one's chosen; choosing one keeps it whatever body follows.
    private var hairStyle: Binding<RiderLook.HairStyle> {
        Binding(get: { look.wornHairStyle }, set: { style in change { $0.hairStyle = style } })
    }

    private func bind<Value>(_ path: WritableKeyPath<RiderLook, Value>) -> Binding<Value> {
        Binding(get: { look[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func swatches<Value: CaseIterable & Hashable>(_ title: String, _ path: WritableKeyPath<RiderLook, Value>,
                                                          _ color: @escaping (Value) -> Color,
                                                          _ name: KeyPath<Value, String>,
                                                          lock: ((Value) -> GarageItem)? = nil) -> some View
        where Value.AllCases == [Value] {
        SwatchPicker(title: title, options: Value.allCases, selection: bind(path), color: color, name: { $0[keyPath: name] },
                     lockedUntil: { value in lock.flatMap { lockedUntil($0(value)) } })
    }

    /// The level an item unlocks at, while the rider is below it.
    private func lockedUntil(_ item: GarageItem) -> Int? {
        progression?.garage.lockedUntil(item)
    }

    /// A picker option, marked with its level and not selectable while locked (unless it's already worn).
    private func option(_ title: String, _ item: GarageItem, worn: Bool) -> some View {
        let locked = worn ? nil : lockedUntil(item)
        return Group {
            if let locked {
                Label("\(title), level \(locked)", systemImage: "lock.fill")
            } else {
                Text(title)
            }
        }
        .selectionDisabled(locked != nil)
    }

    /// Where the rider's level has got them, and the next thing it unlocks.
    private func unlocksSection(_ progression: Progression) -> some View {
        let garage = progression.garage
        return Section {
            LabeledContent("Level \(progression.level.number)", value: "\(garage.unlocked) of \(garage.total) unlocked")
                .font(.rowTitle)
            if let next = garage.next {
                Label("Next: \(next.title) at level \(next.level)", systemImage: "lock.open")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        } footer: {
            Text("XP from training unlocks kits, paints, lenses and wheels. Riding the plan as planned earns the most.")
        }
    }
}

#Preview("Garage") {
    NavigationStack { GarageView() }
        .environment(AppSession.preview())
        .frame(width: 900, height: 700)
}

#Preview("Garage options") {
    GarageOptions(look: RiderLook(build: .woman, jersey: .orange, accent: .navy, design: .chevron, rims: .deep, tanWalls: true)) { _ in }
        .frame(width: 380, height: 900)
}

#Preview("Garage options, locked") {
    GarageOptions(look: .standard, progression: AppSession.preview().training.progression) { _ in }
        .frame(width: 380, height: 900)
}
