#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The month as a grid of weeks with their totals (MAC-101). A workout dragged to another day is moved,
/// or planned again with Option held; a click shows everything about it in a popover.
struct MonthCalendarView: View {
    let viewModel: MonthCalendarViewModel
    let download: CloudDownloadStatus
    /// The direct link with the iPhone (MAC-102); `nil` hides its button.
    var link: MacLinkViewModel?
    @State private var showsLink = false
    @AppStorage("showsFitnessGraph") private var showsGraph = true
    /// Whether the download has lasted long enough to mention: most take a moment.
    @State private var showsDownload = false
    @Environment(\.scenePhase) private var scenePhase
    /// The plan being dragged: the days need it while the pointer is over them, before the drop hands
    /// anything over, to show whether it will move or copy.
    @State private var draggedPlanID: UUID?

    private static let totalsWidth: CGFloat = 150

    var body: some View {
        // Computed once, and not again for every size the window passes through while resized.
        let weeks = viewModel.weeks()
        // The graphs grow with the window.
        GeometryReader { window in
            calendar(weeks, graphsHeight: min(max(window.size.height * 0.46, 380), 600))
        }
        // With the graphs shown the window needs more height to keep the weeks readable.
        .frame(minHeight: showsGraph ? 850 : 600)
        .navigationTitle(viewModel.title)
        .toolbar {
            ToolbarItemGroup {
                Button("Previous Month", systemImage: "chevron.left") {
                    Task { await viewModel.showMonth(offset: -1) }
                }
                .keyboardShortcut(.leftArrow)
                Button("Today") { Task { await viewModel.showToday() } }
                    .keyboardShortcut("t")
                Button("Next Month", systemImage: "chevron.right") {
                    Task { await viewModel.showMonth(offset: 1) }
                }
                .keyboardShortcut(.rightArrow)
                Button("Reload", systemImage: "arrow.clockwise") { reload() }
                    .keyboardShortcut("r")
            }
            ToolbarItem {
                Toggle("Load and Form", systemImage: "chart.xyaxis.line", isOn: $showsGraph)
                    .keyboardShortcut("g")
            }
            if let link {
                ToolbarItem {
                    Button("iPhone", systemImage: "iphone") { showsLink = true }
                        .popover(isPresented: $showsLink) { MacLinkView(link: link) }
                }
            }
        }
        .task(id: download.isDownloading) {
            guard download.isDownloading else {
                showsDownload = false
                return
            }
            // Cancelled, and the notice never shown, when the download ends first.
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            showsDownload = true
        }
        .onCloudImport { reload() }
        // Also when the app comes back to the front, for a change no import event announced.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
    }

    /// The notices, the graphs and the grid.
    private func calendar(_ weeks: [MonthCalendarViewModel.Week], graphsHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            if showsDownload {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Downloading from iCloud… The first time can take many minutes.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.quaternary)
                .accessibilityElement(children: .combine)
            }
            if let count = link?.receiving {
                ReceivingView(count: count)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.quaternary)
            }
            if let message = viewModel.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.yellow.opacity(0.2))
            }
            if showsGraph, let graph = viewModel.graph {
                FitnessGraphPanel(
                    graph: graph, figuresDate: viewModel.graphFiguresDate, note: viewModel.graphNote,
                    chartsHeight: graphsHeight
                )
                Divider()
            }
            HStack(spacing: 0) {
                ForEach(viewModel.weekdaySymbols, id: \.self) { symbol in
                    Text(symbol).frame(maxWidth: .infinity)
                }
                Text("Week").frame(width: Self.totalsWidth)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            Divider()
            ForEach(weeks) { week in
                HStack(spacing: 0) {
                    ForEach(week.days) { day in
                        MonthDayCell(viewModel: viewModel, day: day, draggedPlanID: $draggedPlanID)
                        Divider()
                    }
                    WeekTotalsView(week: week)
                        .frame(width: Self.totalsWidth)
                }
                .frame(maxHeight: .infinity)
                Divider()
            }
        }
    }

    private func reload() {
        Task { await viewModel.load() }
    }
}

/// One day: its date, its races and its workouts, and a place to drop a planned workout.
private struct MonthDayCell: View {
    let viewModel: MonthCalendarViewModel
    let day: MonthCalendarViewModel.Day
    @Binding var draggedPlanID: UUID?
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.date, format: Date.FormatStyle(calendar: viewModel.calendar, timeZone: viewModel.calendar.timeZone).day())
                .font(.callout.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? AnyShapeStyle(.white) : AnyShapeStyle(day.isInMonth ? .primary : .tertiary))
                .padding(.horizontal, 6)
                .background(day.isToday ? Color.accentColor : .clear, in: Capsule())
                .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(day.raceNames, id: \.self) { name in
                        Label(name, systemImage: "flag.checkered")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    ForEach(day.entries) { entry in
                        MonthEntryView(viewModel: viewModel, entry: entry, day: day.date, draggedPlanID: $draggedPlanID)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isTargeted ? Color.accentColor.opacity(0.15) : day.isInMonth ? .clear : Color.secondary.opacity(0.06))
        .contentShape(Rectangle())
        .onDrop(of: [.plainText], delegate: PlanDropDelegate(
            viewModel: viewModel, day: day.date, draggedPlanID: draggedPlanID, isTargeted: $isTargeted
        ))
    }
}

/// A day as a drop target. A `DropDelegate` rather than `dropDestination`, which always shows the copy
/// cursor: a plain drag moves, and shows no "+"; Option copies, and shows it.
private struct PlanDropDelegate: DropDelegate {
    let viewModel: MonthCalendarViewModel
    let day: Date
    let draggedPlanID: UUID?
    @Binding var isTargeted: Bool

    private var wantsCopy: Bool { NSEvent.modifierFlags.contains(.option) }

    private var action: MonthCalendarViewModel.DropAction? {
        draggedPlanID.flatMap { viewModel.dropAction(planID: $0, to: day, wantsCopy: wantsCopy) }
    }

    func dropEntered(info: DropInfo) {
        isTargeted = action != nil
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        switch action {
        case .move: DropProposal(operation: .move)
        case .copy: DropProposal(operation: .copy)
        case nil: DropProposal(operation: .forbidden)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        // Read now: the key can be let go before the dragged id has arrived.
        let copies = wantsCopy
        guard action != nil, let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let id = text.flatMap(UUID.init(uuidString:)) else { return }
            Task { @MainActor in await viewModel.drop(planID: id, on: day, wantsCopy: copies) }
        }
        return true
    }
}

/// One workout on a day.
private struct MonthEntryView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    let day: Date
    @Binding var draggedPlanID: UUID?
    @State private var showsDetails = false

    var body: some View {
        if entry.isDraggable, let planID = entry.planID {
            chip.onDrag {
                draggedPlanID = planID
                return NSItemProvider(object: planID.uuidString as NSString)
            }
        } else {
            chip
        }
    }

    private var chip: some View {
        HStack(alignment: .top, spacing: 4) {
            Image(systemName: entry.symbolName)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.title).lineLimit(1)
                Text(entry.figures)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let note = entry.status.note {
                    Text(note)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(2)
                }
            }
        }
        .font(.caption)
        .padding(4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(entry.status.fill, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: entry.status == .planned ? [3] : []))
                .opacity(entry.status == .completed ? 0 : 0.5)
        }
        .contentShape(Rectangle())
        .onTapGesture { showsDetails = true }
        .popover(isPresented: $showsDetails) {
            WorkoutPopoverView(viewModel: viewModel, entry: entry)
        }
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        // Planned and completed differ only in looks.
        .accessibilityValue(entry.status.spokenValue)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showsDetails = true }
    }

    /// The details, and moving and copying without a drag, for the keyboard and VoiceOver.
    @ViewBuilder private var menu: some View {
        Button("Show Details") { showsDetails = true }
        if let planID = entry.planID {
            Divider()
            moveButton("Move to Today", planID: planID, to: .now, copies: false)
            moveButton("Move a Day Later", planID: planID, to: later(1), copies: false)
            moveButton("Move a Week Later", planID: planID, to: later(7), copies: false)
            moveButton("Plan Again a Week Later", planID: planID, to: later(7), copies: true)
        }
    }

    private func later(_ days: Int) -> Date {
        viewModel.calendar.date(byAdding: .day, value: days, to: day) ?? day
    }

    private func moveButton(_ title: LocalizedStringKey, planID: UUID, to target: Date, copies: Bool) -> some View {
        Button(title) { Task { await viewModel.drop(planID: planID, on: target, wantsCopy: copies) } }
            // A done plan can't be moved: only the copy is offered.
            .disabled(viewModel.dropAction(planID: planID, to: target, wantsCopy: copies) != (copies ? .copy : .move))
    }
}

/// A week's totals: what is still planned, what was done, and what hasn't been uploaded yet.
private struct WeekTotalsView: View {
    let week: MonthCalendarViewModel.Week

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if week.completed.count > 0 {
                totals("Done", week.completed)
            }
            if week.planned.count > 0 {
                totals("Planned", week.planned)
            }
            if week.isIncomplete {
                Label(
                    "Incomplete: \(week.notUploadedCount) not uploaded",
                    systemImage: "arrow.up.circle.badge.clock"
                )
                .font(.caption.weight(.semibold))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func totals(_ label: String, _ totals: MonthCalendarViewModel.Totals) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(label) (\(totals.count))").font(.caption.weight(.semibold))
            Text(MonthCalendarFormat.figures(
                duration: totals.duration, distanceMeters: totals.distanceMeters, isEstimated: totals.isEstimated
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

extension MonthCalendarViewModel.Entry {
    var figures: String {
        MonthCalendarFormat.figures(duration: duration, distanceMeters: distanceMeters, isEstimated: isEstimated)
    }
}

extension MonthCalendarViewModel.Status {
    /// What the entry says about itself beside its figures; planned and completed show by their look.
    var note: String? {
        switch self {
        case .planned, .completed: nil
        case .missed: "Missed"
        case .doneNotUploaded: "Done, not yet uploaded"
        }
    }

    /// What VoiceOver adds for the statuses that have no ``note``.
    var spokenValue: String {
        switch self {
        case .planned: "Planned"
        case .completed: "Completed"
        case .missed, .doneNotUploaded: ""
        }
    }

    var fill: Color {
        switch self {
        case .planned, .missed: .clear
        case .doneNotUploaded: .green.opacity(0.1)
        case .completed: .green.opacity(0.25)
        }
    }
}
#endif
