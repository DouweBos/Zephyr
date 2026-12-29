// Components/RiderViews.swift
// Zephyr
//
// The riders sharing a Mac: their initials badge, "Who's riding?" at launch, and the switcher at the foot of the sidebar.

import SwiftUI
import ZephyrKit

/// A rider's initials in the accent circle, as the account row shows them.
struct RiderInitials: View {
    let profile: AccountProfile
    var size: CGFloat = 40
    var dimmed = false

    var body: some View {
        Text(profile.initials)
            .font(size > 48 ? .title2.weight(.semibold) : .rowTitle)
            .foregroundStyle(Theme.onAccent)
            .frame(width: size, height: size)
            .background(dimmed ? Theme.textSecondary : Theme.accent, in: Circle())
            .accessibilityHidden(true)
    }
}

/// One rider on the picker: who, and whether they need to sign in again.
struct RiderChoice: Identifiable, Equatable {
    var id: String { rider.id }
    let rider: Rider
    let isSignedIn: Bool
    let isDefault: Bool
}

/// "Who's riding?": every rider signed in on this Mac, the last one first in focus, and Add rider.
struct RiderPickerView: View {
    let choices: [RiderChoice]
    /// Whether a rider already starts without asking (the picker came from the switcher).
    var startsWithoutAsking = false
    /// The rider picked, and whether Zephyr should open as them from now on without asking.
    let choose: (Rider, Bool) -> Void
    let add: () -> Void
    @State private var startAsMe: Bool?

    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            Text("Who's riding?").font(.pageTitle)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 170), spacing: Theme.Spacing.lg)],
                      spacing: Theme.Spacing.lg) {
                ForEach(choices) { choice in
                    Button { choose(choice.rider, startAsMe ?? startsWithoutAsking) } label: { tile(choice) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(label(choice))
                        .keyboardShortcut(choice.isDefault ? .defaultAction : nil)
                }
                Button(action: add) {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 72, height: 72)
                            .background(Theme.background, in: Circle())
                        Text("Add rider").font(.rowTitle)
                        Text(" ").font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .card()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add rider")
            }
            .frame(maxWidth: 560)
            Toggle("Start as me without asking", isOn: Binding(get: { startAsMe ?? startsWithoutAsking }, set: { startAsMe = $0 }))
                .accessibilityHint("Zephyr opens as the rider you pick next, without asking who's riding")
            Text("Pick yourself with this on and Zephyr opens as you from now on. Who's Riding? in the switcher asks again.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    private func tile(_ choice: RiderChoice) -> some View {
        VStack(spacing: Theme.Spacing.sm) {
            RiderInitials(profile: choice.rider.profile, size: 72, dimmed: !choice.isSignedIn)
            Text(choice.rider.profile.displayName).font(.rowTitle).lineLimit(1)
            Text(caption(choice)).font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .card()
        .overlay {
            if choice.isDefault {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.accent, lineWidth: 2)
            }
        }
    }

    private func caption(_ choice: RiderChoice) -> String {
        if !choice.isSignedIn { return "Sign in again" }
        return choice.isDefault ? "Rode last" : " "
    }

    private func label(_ choice: RiderChoice) -> String {
        [choice.rider.profile.displayName, choice.isSignedIn ? nil : "needs to sign in again", choice.isDefault ? "rode last" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// Who rides now, at the foot of the Mac's sidebar: a menu of the other riders, Add rider and Who's riding.
struct RiderSwitcher: View {
    let active: Rider?
    let choices: [RiderChoice]
    let isRiding: Bool
    let switchTo: (Rider) -> Void
    let add: () -> Void
    let showPicker: () -> Void
    /// The rider Zephyr opens as without asking, if one chose it; the menu offers to ask again.
    var startsAs: Rider?
    var askAtLaunch: () -> Void = {}

    var body: some View {
        Menu {
            ForEach(choices) { choice in
                Button { switchTo(choice.rider) } label: {
                    if choice.rider.id == active?.id {
                        Label(choice.rider.profile.displayName, systemImage: "checkmark")
                    } else {
                        Text(choice.isSignedIn ? choice.rider.profile.displayName : "\(choice.rider.profile.displayName) (sign in again)")
                    }
                }
                .disabled(isRiding && choice.rider.id != active?.id)
            }
            Divider()
            Button("Add Rider", systemImage: "person.badge.plus", action: add).disabled(isRiding)
            if choices.count > 1 {
                Button("Who's Riding?", systemImage: "person.2", action: showPicker).disabled(isRiding)
            }
            if startsAs != nil {
                Button("Ask Who's Riding at Launch", systemImage: "person.crop.circle.badge.questionmark", action: askAtLaunch)
            }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if let active {
                    RiderInitials(profile: active.profile, size: 28)
                    Text(active.profile.displayName).font(.rowTitle).lineLimit(1)
                } else {
                    Image(systemName: "person.crop.circle").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                    Text("Add Rider").font(.rowTitle)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(active.map { "Riding as \($0.profile.displayName). Switch rider" } ?? "Add rider")
    }
}

extension RiderChoice {
    static let previews: [RiderChoice] = MockAccountAuth.fixtures.enumerated().map { index, account in
        RiderChoice(rider: Rider(id: account.id, profile: account.profile), isSignedIn: index < 2, isDefault: index == 0)
    }
}

#Preview("Who's riding") {
    RiderPickerView(choices: RiderChoice.previews, choose: { _, _ in }, add: {})
        .frame(width: 720, height: 480)
}

#Preview("Rider switcher") {
    RiderSwitcher(active: RiderChoice.previews[0].rider, choices: RiderChoice.previews, isRiding: false,
                  switchTo: { _ in }, add: {}, showPicker: {})
        .padding()
        .frame(width: 220)
        .background(Theme.background)
}
