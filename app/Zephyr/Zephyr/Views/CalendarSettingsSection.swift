// Views/CalendarSettingsSection.swift
// Zephyr
//
// Settings' Calendar section: Plan in your calendar's switch, what the Zephyr calendar holds, and refused access.

import SwiftUI
import ZephyrKit

struct CalendarSettingsSection: View {
    @Environment(AppSession.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var confirmsOff = false

    private var sync: CalendarSyncStore { app.calendarSync }

    var body: some View {
        Section {
            Toggle("Plan in your calendar", isOn: Binding(get: { sync.isEnabled }, set: { on in
                if on { Task { await sync.turnOn() } } else { confirmsOff = true }
            }))
            if sync.isEnabled {
                LabeledContent {
                    if sync.isSyncing { ProgressView().controlSize(.small) } else { Text(summary).font(.monoCaption) }
                } label: {
                    Label("Calendar", systemImage: "calendar")
                }
            } else if sync.isDenied {
                Text("Zephyr can't reach your calendars. Allow full access for Zephyr in \(Self.privacyPlace).")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Button("Open Settings") { if let url = Self.privacyURL { openURL(url) } }
            }
            if let error = sync.error {
                Text(error).font(.caption).foregroundStyle(Theme.danger)
            }
        } header: {
            Text("Calendar")
        } footer: {
            Text(Self.explanation)
        }
        .confirmationDialog("Turn off Plan in your calendar?", isPresented: $confirmsOff, titleVisibility: .visible) {
            Button("Remove events, keep the calendar") { Task { await sync.turnOff(deletingCalendar: false) } }
            Button("Remove events and the calendar", role: .destructive) { Task { await sync.turnOff(deletingCalendar: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Zephyr removes the sessions it added. Deleting the calendar also removes anything else you put in it.")
        }
    }

    static let explanation = "Zephyr keeps a calendar of its own, named for you, with each planned session on its day: all day, "
        + "or at your training time with an alert half an hour before (set times under Available time). Each carries its purpose, "
        + "targets and load, and a finished one says it's done with the ride's numbers. It follows your plan as it changes and "
        + "only ever touches its own events."

    private var summary: String {
        let title = sync.calendar.title
        guard sync.sessionCount > 0, let last = sync.lastDay else { return "\(title) · no sessions ahead" }
        return "\(title) · \(sync.sessionCount) sessions through \(Format.dayMonth(last))"
    }

    #if os(macOS)
    private static let privacyPlace = "System Settings, Privacy & Security, Calendars"
    private static let privacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    #else
    private static let privacyPlace = "Settings, Zephyr, Calendars"
    private static let privacyURL = URL(string: UIApplication.openSettingsURLString)
    #endif
}

#Preview("Calendar settings, off") {
    Form { CalendarSettingsSection() }
        .formStyle(.grouped)
        .environment(AppSession.preview())
}

#Preview("Calendar settings, on") {
    let app = AppSession.preview()
    Form { CalendarSettingsSection() }
        .formStyle(.grouped)
        .environment(app)
        .task { await app.calendarSync.turnOn() }
}

#Preview("Calendar settings, denied") {
    let app = AppSession.preview(calendar: MockPlanCalendar(access: .denied))
    Form { CalendarSettingsSection() }
        .formStyle(.grouped)
        .environment(app)
}
