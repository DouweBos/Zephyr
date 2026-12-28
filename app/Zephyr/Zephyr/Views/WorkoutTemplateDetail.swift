// Views/WorkoutTemplateDetail.swift
// Zephyr
//
// One workout before riding it: its shape, what each step asks for at the rider's numbers, how to ride it outdoors,
// and the ways to ride or export it.

import SwiftUI
import UniformTypeIdentifiers
import ZephyrKit

struct WorkoutTemplateDetail: View {
    @Environment(AppSession.self) private var app
    @State private var template: WorkoutTemplate
    @State private var units: WorkoutBreakdownView.Units = .watts
    @State private var builder: WorkoutBuilderModel?
    @Environment(\.dismiss) private var dismiss

    init(template: WorkoutTemplate) {
        _template = State(initialValue: template)
    }

    private var lengths: [WorkoutTemplate] { WorkoutLibrary.lengths(of: template.family) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header
                WorkoutProfileView(steps: template.steps, height: 120).card()
                rideButtons
                if template.isCustom, app.isSignedIn {
                    CustomWorkoutActions(template: template) { dismiss() }
                }
                targets
                steps
                outdoors
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(template.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: ZwoFile(template: template, ftp: app.training.ftp),
                          preview: SharePreview("\(template.name).zwo")) {
                    Label("Export workout", systemImage: "square.and.arrow.up")
                }
            }
            if app.isSignedIn {
                ToolbarItem(placement: .secondaryAction) {
                    Button(action: edit) {
                        Label(template.isCustom ? "Edit" : "Edit a copy", systemImage: "square.and.pencil")
                    }
                }
            }
        }
        .sheet(item: $builder) { model in
            WorkoutBuilderView(model: model) { saved in
                if let edited = saved.template { template = edited }
            }
            .sheetFrame(width: 620, height: 720)
        }
    }

    /// Your own workout opens as it is; a catalog one as a copy that becomes yours.
    private func edit() {
        if template.isCustom, let workout = app.training.customWorkout(id: template.id) {
            builder = WorkoutBuilderModel(editing: workout)
        } else {
            builder = WorkoutBuilderModel(copying: template)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(template.category.title.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(template.summary).foregroundStyle(Theme.textSecondary)
            if lengths.count > 1 {
                Picker("Length", selection: $template) {
                    ForEach(lengths) { Text(Format.minutes($0.durationMinutes())).tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading,
                      spacing: Theme.Spacing.md) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { $0.element }
            }
        }
    }

    private var tiles: [MetricTile] {
        [MetricTile(label: "Indoor", value: Format.minutes(template.durationMinutes(for: .indoor))),
         MetricTile(label: "Load", value: Format.tss(template.tss())),
         MetricTile(label: "IF", value: String(format: "%.2f", template.intensityFactor())),
         MetricTile(label: "Peak", value: "\(Int((template.peakTarget * 100).rounded()))%")]
    }

    @ViewBuilder private var rideButtons: some View {
        VStack(spacing: Theme.Spacing.sm) {
            #if os(macOS)
            // Zephyr Ride is offline and needs no account; the plain ERG ride does.
            Button { app.openZephyrRide(template: template) } label: {
                Label("Start in Zephyr Ride", systemImage: AppTab.zephyrRide.symbol).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            #endif
            if app.isSignedIn {
                Button { app.startRide(template: template) } label: {
                    Label(Self.plainRideTitle, systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .modifier(PlainRideStyle())
            } else {
                Button { app.showsSignIn = true } label: {
                    Label("Sign in to ride it", systemImage: "person.crop.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    #if os(macOS)
    private static let plainRideTitle = "Ride without the world"
    #else
    private static let plainRideTitle = "Ride it now"
    #endif

    @ViewBuilder private var targets: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Your targets").font(.headline).foregroundStyle(Theme.textPrimary)
            if app.isSignedIn {
                HStack(alignment: .bottom, spacing: Theme.Spacing.xl) {
                    MetricTile(label: "FTP", value: "\(Int(app.training.ftp.rounded())) W")
                    MetricTile(label: "Threshold HR", value: "\(Int(app.training.profile.thresholdHeartRate.rounded())) bpm")
                    Spacer()
                    editNumbers
                }
                Picker("Show targets as", selection: $units) {
                    ForEach(WorkoutBreakdownView.Units.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } else {
                Text("Targets show as a share of FTP. Sign in to see your watts and heart rate.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
    }

    @ViewBuilder private var editNumbers: some View {
        #if os(macOS)
        SettingsLink { Text("Edit") }
        #else
        Button("Edit") { app.select(.settings) }
        #endif
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Step by step").font(.headline).foregroundStyle(Theme.textPrimary)
            WorkoutBreakdownView(breakdown: WorkoutBreakdown(template: template),
                                 ftp: app.isSignedIn ? app.training.ftp : nil,
                                 thresholdHeartRate: app.isSignedIn ? app.training.profile.thresholdHeartRate : nil,
                                 units: app.isSignedIn ? units : .percent)
        }
        .card()
    }

    private var outdoors: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Outdoors", systemImage: RideVariant.outdoor.symbol).font(.headline).foregroundStyle(Theme.textPrimary)
            Text(template.category.outdoorCue).font(.subheadline).foregroundStyle(Theme.textSecondary)
            Text("About \(Format.minutes(template.durationMinutes(for: .outdoor))) on the road.")
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The plain ERG ride is the main action on iPhone and iPad, second to Zephyr Ride on the Mac.
private struct PlainRideStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.buttonStyle(.bordered).controlSize(.large)
        #else
        content.buttonStyle(.borderedProminent).controlSize(.large)
        #endif
    }
}

/// The workout as a Zwift file, at the rider's FTP, for sharing to Zwift, TrainerRoad or a head unit's app.
struct ZwoFile: Transferable {
    let template: WorkoutTemplate
    let ftp: Double

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .xml) { file in
            Data(ZwoWriter.xml(for: file.template, ftp: file.ftp).utf8)
        }
        .suggestedFileName { "\($0.template.name).zwo" }
    }
}

#Preview("Workout template") {
    let app = AppSession.preview()
    NavigationStack { WorkoutTemplateDetail(template: WorkoutLibrary.templates(in: .threshold)[0]) }
        .environment(app)
}

#Preview("Workout template, signed out") {
    let app = AppSession.mock(signedIn: false)
    NavigationStack { WorkoutTemplateDetail(template: WorkoutLibrary.templates(in: .threshold)[0]) }
        .environment(app)
}
