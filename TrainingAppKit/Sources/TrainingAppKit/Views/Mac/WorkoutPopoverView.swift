#if os(macOS)
import SwiftUI
import TrainingCore

/// The popover on a workout in the calendar (MAC-101): everything there is to see about it. Editing comes
/// with the workout builder (MAC-104).
struct WorkoutPopoverView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    @State private var details: MonthCalendarViewModel.EntryDetails?
    @State private var hasRead = false
    @State private var contentHeight: CGFloat = 0
    /// The recorded step picked among the cards, shown on the charts.
    @State private var highlightedStepID: Int?

    private static let width: CGFloat = 440
    private static let maximumHeight: CGFloat = 640

    var body: some View {
        // As high as its content, scrolling beyond the maximum: a popover can't size a bare scroll view.
        ScrollView {
            content
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .frame(width: Self.width, height: min(max(contentHeight, 80), Self.maximumHeight))
        // Read again after a reload: the iPhone's changes can arrive while the popover is open.
        .task(id: ReadKey(entry: entry, revision: viewModel.revision)) {
            details = await viewModel.details(of: entry)
            hasRead = true
        }
    }

    private struct ReadKey: Equatable {
        let entry: MonthCalendarViewModel.Entry
        let revision: Int
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(entry.title, systemImage: entry.symbolName).font(.headline)
                if let details {
                    Text(details.date, format: dateFormat(withTime: entry.status == .completed))
                        .foregroundStyle(.secondary)
                }
                if let note = entry.status.note {
                    Text(note).font(.callout.weight(.semibold))
                }
            }
            switch details?.content {
            case .completed(let completed):
                completedContent(completed)
            case .planned(let planned):
                plannedContent(planned)
            case nil:
                if hasRead {
                    Text("This workout couldn't be read. It may no longer be there.")
                } else {
                    ProgressView()
                }
            }
        }
    }

    private func dateFormat(withTime: Bool) -> Date.FormatStyle {
        let calendar = viewModel.calendar
        let day = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide).year()
        return withTime ? day.hour().minute() : day
    }

    @ViewBuilder private func plannedContent(_ planned: MonthCalendarViewModel.EntryDetails.Planned) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            row("Planned", entry.figures)
            if let load = planned.load {
                let text = EstimateMarker.text("\(Int(load.rounded()))", isEstimated: planned.isLoadEstimated)
                row("Training Load (TRIMP)", text, spoken: EstimateMarker.spokenForm(of: text))
            }
        }
        if entry.status == .doneNotUploaded {
            Text("The figures are the plan's. The workout's own arrive with an upload from the iPhone.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if planned.isWorkoutMissing {
            Text("This plan's workout is no longer in the library.")
        } else {
            section("Steps") { WorkoutStepCardList(blocks: planned.steps) }
        }
    }

    @ViewBuilder private func completedContent(_ completed: MonthCalendarViewModel.EntryDetails.Completed) -> some View {
        let activity = completed.activity
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            row("Sport", activity.activity.sport.displayName)
            if let venue = activity.activity.venue {
                row("Venue", venue.displayName)
            }
            if let name = completed.plannedName {
                row("Completes", name)
            }
            row("Duration", activity.durationText)
            if let meters = activity.summary.distanceMeters {
                row("Distance", activity.distanceText(meters))
            }
            if let heartRate = activity.summary.averageHeartRateBPM {
                row("Average Heart Rate", "\(Int(heartRate.rounded())) bpm")
            }
            if activity.summary.load.confidence > 0 {
                row("Training Load (TRIMP)", activity.loadText, spoken: EstimateMarker.spokenForm(of: activity.loadText))
            }
        }
        if activity.summary.load.confidence <= 0 {
            Text("Load could not be computed for this activity.").foregroundStyle(.secondary)
        } else if activity.isLoadFromPerceivedEffort {
            Text("Load estimated from perceived effort rather than heart rate.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if activity.chartData.hasHeartRate {
            section("Heart Rate Over Time") {
                ActivityHeartRateChart(data: activity.chartData, highlightedStepID: highlightedStepID)
                ActivityStepLegend(steps: activity.chartData.steps)
            }
        }
        if activity.chartData.hasPace {
            section(DistanceSystem.deviceDefault == .metric ? "Pace Over Time (min/km)" : "Pace Over Time (min/mi)") {
                ActivityPaceChart(
                    data: activity.chartData, distanceSystem: .deviceDefault, highlightedStepID: highlightedStepID
                )
            }
        }
        if activity.summary.timeInZone.total > 0 {
            section("Time in Zone") {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    ForEach(HeartRateZone.allCases, id: \.self) { zone in
                        GridRow {
                            HStack(spacing: 6) {
                                Circle().fill(zone.color).frame(width: 8, height: 8).accessibilityHidden(true)
                                Text("Zone \(zone.rawValue)")
                            }
                            Text(activity.zoneText(zone: zone.rawValue))
                        }
                    }
                }
                Text(activity.polarizedText).font(.callout).foregroundStyle(.secondary)
            }
        }
        if !completed.steps.isEmpty {
            section(completed.stepsAreRecorded ? "Recorded Steps" : "Planned Steps") {
                WorkoutStepCardList(
                    blocks: completed.steps,
                    selection: completed.stepsAreRecorded ? $highlightedStepID : nil,
                    afterPlan: completed.after
                )
            }
        }
    }

    private func row(_ label: String, _ value: String, spoken: String? = nil) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).accessibilityLabel(spoken ?? value)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }
}
#endif
