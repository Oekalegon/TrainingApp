#if os(macOS)
import AppKit
import SwiftUI
import TrainingCore
import UniformTypeIdentifiers

/// The month as a grid of weeks with their totals (MAC-101), with the workout library on the left. A workout
/// dragged to another day is moved, or planned again with Option held; one dragged from the library is
/// planned there (MAC-104); a click selects a workout, and the inspector shows everything about it. The
/// athlete's own workouts are made and changed in a sheet over it. The micro-cycles of the plan in use run
/// as a band over their days (MAC-106). Days and weeks can be selected, which the graphs mark, as are the
/// days of a selected meso- or micro-cycle, and a day with an error or warning in what is planned has an
/// icon (MAC-111).
struct MonthCalendarView: View {
    let viewModel: MonthCalendarViewModel
    let download: CloudDownloadStatus
    /// The direct link with the iPhone (MAC-102); `nil` hides its button.
    var link: MacLinkViewModel?
    /// The map blocks being built (MVP4-106), for the status bar.
    var maps: MacMapsModel?
    /// How far the heights of the blocks are being made (IOS-165); `nil` while none are.
    var heights: HeightsProgress?
    @State private var showsLink = false
    @AppStorage("showsFitnessGraph") private var showsGraph = true
    /// The charts' height dragged to; zero while it follows the window.
    @AppStorage("fitnessGraphHeight") private var graphHeight = 0.0
    @AppStorage("showsWorkoutInspector") private var showsInspector = true
    @AppStorage("showsWorkoutLibrary") private var showsLibrary = true
    @State private var main = MainContent()
    @Environment(\.activityRouteSource) private var routeSource
    /// Whether the download has lasted long enough to mention: most take a moment.
    @State private var showsDownload = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.undoManager) private var undoManager
    /// Whether the calendar has the keyboard, for the Delete key.
    @FocusState private var isCalendarFocused: Bool
    /// What is being dragged: the days need it while the pointer is over them, before the drop hands
    /// anything over, to show what the drop will do.
    @State private var drag: CalendarDrag?

    private static let totalsWidth: CGFloat = 150
    /// Seven days wide enough to read a workout's name in, and the week's totals.
    private static let calendarMinWidth: CGFloat = 700
    private static let inspectorMinWidth: CGFloat = 320
    @Environment(\.textScale) private var textScale

    /// What the calendar and whatever is shown beside it need at least.
    private var minWidth: CGFloat {
        Self.calendarMinWidth + (showsLibrary ? PanelWidth.library.lowerBound : 0)
            + (showsInspector ? Self.inspectorMinWidth : 0)
    }

    var body: some View {
        // Computed once, and not again for every size the window passes through while resized.
        let weeks = viewModel.weeks()
        ResizableLeadingPanel(isShown: showsLibrary, contentMinWidth: Self.calendarMinWidth) {
            LibraryPanel(viewModel: viewModel, drag: $drag)
        } content: {
            switch main.kind {
            case .plan:
                // The graphs take what the weeks can spare; the weeks fill the rest.
                GeometryReader { window in
                    calendar(
                        weeks,
                        graphs: MacLayout.graphs(
                            window: window.size.height, weeks: weeks.count, textScale: textScale,
                            chosen: graphHeight > 0 ? graphHeight : nil),
                        window: window.size.height)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($isCalendarFocused)
                .onDeleteCommand { Task { await viewModel.deleteSelected() } }
            case .map:
                mapContent
            }
        }
        // Low enough for a laptop's screen: the graphs give way to the weeks.
        .frame(minHeight: 600)
        .onExitCommand {
            // Escape finishes a drawing, which is saved already, and shows the course.
            if let draft = main.draft {
                if draft.isSaved { main.show(courseID: draft.courseID) } else { main.discardDrawing() }
            } else {
                viewModel.deselect()
            }
        }
        .inspector(isPresented: $showsInspector) {
            inspector(viewModel.selectedEntry(in: weeks))
                .inspectorColumnWidth(min: Self.inspectorMinWidth, ideal: 420, max: 640)
        }
        .frame(minWidth: minWidth)
        // A library that is put away keeps no selection nobody can see.
        .onChange(of: showsLibrary) {
            if !showsLibrary && viewModel.hasLibrarySelection { viewModel.deselect() }
        }
        // Here, not in the sidebar, which can be put away: the days have icons for what is found (MAC-111).
        .task(id: viewModel.revision) { await viewModel.reloadIssues() }
        .modifier(CourseDrawingFollowing(viewModel: viewModel, main: main, showsInspector: $showsInspector))
        // Selecting a workout is asking to see it.
        .onChange(of: viewModel.inspectorRequests) {
            showsInspector = true
            // A race or goal just made has the cursor in its name instead.
            let isShownRecord = viewModel.hasRecordSelection
            // One picked in the sidebar's list leaves the keyboard there.
            let keepsFocus = viewModel.keepsSidebarFocus
            viewModel.keepsSidebarFocus = false
            if !keepsFocus, viewModel.selectedEntryID != nil || (isShownRecord && viewModel.newItemID == nil) {
                isCalendarFocused = true
            }
        }
        // Changes to the plans are undone with the window's Command-Z, like any other.
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { viewModel.undoManager = undoManager }
        .onDisappear { undoManager?.removeAllActions(withTarget: viewModel) }
        .sheet(item: Binding(get: { viewModel.templateEditor }, set: { viewModel.templateEditor = $0 })) { editor in
            WorkoutTemplateEditorSheet(viewModel: editor)
        }
        .confirmationDialog(
            "Delete “\(viewModel.templateToDelete?.template.name ?? "")”?",
            isPresented: Binding(
                get: { viewModel.templateToDelete != nil }, set: { if !$0 { viewModel.templateToDelete = nil } }
            ),
            titleVisibility: .visible, presenting: viewModel.templateToDelete
        ) { entry in
            Button("Delete Workout", role: .destructive) { Task { await viewModel.deleteTemplate(id: entry.id) } }
        } message: { entry in
            Text(WorkoutTemplateDetailView.deleteMessage(planCount: entry.planCount))
        }
        .modifier(CourseDialogs(viewModel: viewModel))
        .modifier(ArchivePlanConfirmation(
            pending: Binding(get: { viewModel.planToArchive }, set: { viewModel.planToArchive = $0 })
        ) { await viewModel.archive(trainingPlanID: $0.id) })
        .confirmationDialog(
            "Delete “\(viewModel.planToDelete?.plan.name ?? "")”?",
            isPresented: Binding(
                get: { viewModel.planToDelete != nil }, set: { if !$0 { viewModel.planToDelete = nil } }
            ),
            titleVisibility: .visible, presenting: viewModel.planToDelete
        ) { entry in
            Button("Delete Plan", role: .destructive) { Task { await viewModel.delete(trainingPlanID: entry.id) } }
        } message: { entry in
            Text("The plan, its cycles and its planned workouts (\(entry.workoutCount)) are removed. This can't be undone.")
        }
        // The shortcuts of Command-N and Shift-Command-N: one on an item of a menu only works while the menu
        // is open, and one in the sidebar only while it and the right side of it are shown.
        .background {
            Group {
                Button("Plan Workout") { plan(on: viewModel.defaultPlanningDay()) }
                    .keyboardShortcut("n")
                Button("New Workout") { viewModel.newTemplate() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        // After the inspector, which tells it the route.
        .environment(\.mainContent, main)
        .navigationTitle(viewModel.title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Toggle("Library", systemImage: "books.vertical", isOn: $showsLibrary)
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .help("Show the plans and workouts")
            }
            ToolbarItem(placement: .principal) {
                Picker("View", selection: Binding(get: { main.kind }, set: { kind in
                    // The map shows what the panel does: a selected course, or a workout's route.
                    if kind == .map, let course = viewModel.selectedCourse {
                        main.show(courseID: course.id)
                    } else {
                        main.choose(kind)
                    }
                })) {
                    ForEach(MainContent.Kind.allCases) { kind in
                        Label(kind.title, systemImage: kind.symbolName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .help("Show the plan or the map")
            }
            ToolbarItemGroup {
                Button("Previous Month", systemImage: "chevron.left") {
                    Task { await viewModel.showMonth(offset: -1) }
                }
                .keyboardShortcut(.leftArrow)
                .disabled(main.kind != .plan)
                Button("Today") { Task { await viewModel.showToday() } }
                    .keyboardShortcut("t")
                    .disabled(main.kind != .plan)
                Button("Next Month", systemImage: "chevron.right") {
                    Task { await viewModel.showMonth(offset: 1) }
                }
                .keyboardShortcut(.rightArrow)
                .disabled(main.kind != .plan)
                Button("Reload", systemImage: "arrow.clockwise") { reload() }
                    .keyboardShortcut("r")
            }
            ToolbarItem {
                Toggle("Graphs", systemImage: "chart.xyaxis.line", isOn: $showsGraph)
                    .keyboardShortcut("g")
                    .help("Show or hide the load and form graphs (⌘G)")
                    .disabled(main.kind != .plan)
            }
            ToolbarItem {
                Toggle("Inspector", systemImage: "sidebar.trailing", isOn: $showsInspector)
                    .keyboardShortcut("i", modifiers: [.command, .option])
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
        // After iCloud brought changes in, also by an import that ended while the calendar was still loading, before this
        // view was here to hear of it.
        .task(id: download.finishedImports) {
            // iCloud often delivers several in a row: the next one cancels this wait.
            guard viewModel.hasUnreadImports, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            reload()
        }
        // Also when the app comes back to the front, for a change no import event announced.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
    }

    /// The map: a workout's route or a course when one was opened, else the athlete's maps alone.
    @ViewBuilder private var mapContent: some View {
        switch main.shown {
        case .workout(let track):
            MainRouteMapView(track: track)
                // Another workout's route is another map.
                .id(ObjectIdentifier(track.map))
        case .course(let id) where viewModel.courses.courses.contains { $0.id == id }:
            MainCourseMapView(courseID: id, viewModel: viewModel, main: main)
                .id(id)
        case .drawing(let draft):
            if let routeSource {
                CourseDrawingView(
                    library: routeSource.library, courses: viewModel.courses, mapFor: draft.drawing,
                    // A new one where the map last looked; a changed one at the course.
                    start: draft.isNew ? MapCamera.stored().map { ($0.center, $0.zoom) } : nil)
                .id(ObjectIdentifier(draft))
            }
        case .nothing, .course:
            if let routeSource {
                MacMapView(library: routeSource.library, model: viewModel.model)
            } else {
                ContentUnavailableView("No Map", systemImage: "map", description: Text("Maps are not available."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private func inspector(_ entry: MonthCalendarViewModel.Entry?) -> some View {
        if let draft = main.draft {
            CourseDrawingInspectorView(draft: draft) {
                // A saved one is asked about, as any course; ``CourseDrawingFollowing`` ends the drawing when it is gone.
                if draft.isSaved { viewModel.askToDelete(courseID: draft.courseID) } else { main.discardDrawing() }
            }
            .id(ObjectIdentifier(draft))
        } else if let entry {
            // A new view for another workout: nothing of the last one's details or picked step stays.
            WorkoutInspectorView(viewModel: viewModel, entry: entry)
                .id(entry.id)
        } else if let template = viewModel.selectedTemplate() {
            TemplateInspectorView(viewModel: viewModel, entry: template)
                .id(template.id)
        } else if let race = viewModel.selectedRace {
            RaceInspectorView(viewModel: viewModel, race: race)
                .id(race.id)
        } else if let goal = viewModel.selectedGoal {
            GoalInspectorView(viewModel: viewModel, goal: goal)
                .id(goal.id)
        } else if let id = viewModel.selectedPlanID {
            PlanInspectorView(viewModel: viewModel, planID: id)
                .id(id)
        } else if let id = viewModel.selectedCycleID {
            CycleInspectorView(viewModel: viewModel, cycleID: id)
                .id(id)
        } else if let course = viewModel.selectedCourse {
            CourseInspectorView(viewModel: viewModel, course: course)
                .id(course.id)
        } else if let day = viewModel.planningDay {
            WorkoutChooserView(viewModel: viewModel, day: day)
        } else {
            ContentUnavailableView {
                Label("No Workout Selected", systemImage: "figure.run")
            } description: {
                Text("Click a workout in the calendar to see it here.")
            } actions: {
                Button("Plan Workout") { plan(on: viewModel.defaultPlanningDay()) }
            }
        }
    }

    private func plan(on day: Date) {
        viewModel.startPlanning(on: day)
    }

    /// The graphs, the grid and the status bar.
    private func calendar(
        _ weeks: [MonthCalendarViewModel.Week], graphs: MacLayout.Graphs, window: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            if showsGraph, let graph = viewModel.graph {
                FitnessGraphPanel(
                    viewModel: viewModel, graph: graph, figuresDate: viewModel.graphFiguresDate,
                    note: viewModel.graphNote, chartsHeight: graphs.height, isCompact: graphs.isCompact
                )
                GraphResizeHandle(height: graphs.height) { height in
                    // What fits now is kept, so a drag past the end doesn't have to be dragged back first.
                    graphHeight = MacLayout.graphs(
                        window: window, weeks: weeks.count, textScale: textScale, chosen: height).height
                } reset: {
                    graphHeight = 0
                }
            }
            HStack(spacing: 0) {
                ForEach(viewModel.weekdaySymbols, id: \.self) { symbol in
                    Text(symbol).frame(maxWidth: .infinity)
                }
                Text("Week").frame(width: totalsWidth)
            }
            .appFont(.title3.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            Divider()
            weekRows(weeks)
            CalendarStatusBar(
                isDownloading: showsDownload, receiving: link?.receiving, sentMapBlocks: link?.sentMapBlocks ?? 0,
                errorMessage: viewModel.statusError,
                maps: maps?.status ?? .idle,
                heights: heights
            )
        }
    }

    private var totalsWidth: CGFloat { Self.totalsWidth * textScale }

    /// The weeks, each with its cycles above it, sharing the height the graphs leave.
    @ViewBuilder private func weekRows(_ weeks: [MonthCalendarViewModel.Week]) -> some View {
        // In every week once one has cycles, so that the days stay level.
        let showsCycles = weeks.contains { !$0.cycles.isEmpty }
        ForEach(weeks) { week in
            if showsCycles {
                CycleBand(viewModel: viewModel, segments: week.cycles)
                    .padding(.trailing, totalsWidth)
            }
            HStack(spacing: 0) {
                ForEach(week.days) { day in
                    MonthDayCell(viewModel: viewModel, day: day, drag: $drag) {
                        select([day.date])
                    }
                    Divider()
                }
                WeekTotalsView(
                    week: week, isSelected: viewModel.isSelected(week), hint: viewModel.selectionHint(for: week)
                ) {
                    select(week.days.map(\.date))
                }
                .frame(width: totalsWidth)
            }
            .frame(maxHeight: .infinity)
            Divider()
        }
    }

    /// A click on a day or a week's totals: Shift extends the selected days, Command adds or takes away.
    private func select(_ days: [Date]) {
        let keys = NSEvent.modifierFlags
        let mode: MonthCalendarViewModel.DaySelectionMode =
            keys.contains(.command) ? .toggle : keys.contains(.shift) ? .extend : .replace
        viewModel.select(days: days, mode: mode)
        // For Escape, which takes the selection away.
        isCalendarFocused = true
    }

    private func reload() {
        Task { await viewModel.load() }
    }
}

/// One day: its date, an icon when something is wrong on it, its races and its workouts, and a place to
/// drop a workout.
private struct MonthDayCell: View {
    @Environment(\.textScale) private var textScale
    let viewModel: MonthCalendarViewModel
    let day: MonthCalendarViewModel.Day
    @Binding var drag: CalendarDrag?
    /// A click on the day beside its races and workouts.
    let select: () -> Void
    @State private var isTargeted = false
    @State private var isHovered = false

    private var isSelected: Bool { viewModel.isSelected(day: day.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(day.date, format: Date.FormatStyle(calendar: viewModel.calendar, timeZone: viewModel.calendar.timeZone).day())
                    .appFont(.title3.weight(day.isToday ? .bold : .regular))
                    .foregroundStyle(day.isToday ? AnyShapeStyle(.white) : AnyShapeStyle(day.isInMonth ? .primary : .tertiary))
                    .padding(.horizontal, 6)
                    .background(day.isToday ? Color.accentColor : .clear, in: Capsule())
                    .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                    .accessibilityValue(viewModel.issueMark(on: day.date) == nil ? "" : "Has the selected issue")
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select() }
                    .accessibilityActions {
                        if viewModel.canPlan(on: day.date) {
                            Button("Plan Workout") { plan() }
                            Button("New Race") { newRace() }
                        }
                    }
                if let issues = viewModel.dayIssues(on: day.date) {
                    // The shape differs besides the colour, and the words are in the tooltip.
                    Image(systemName: issues.severity.symbolName)
                        .foregroundStyle(issues.severity == .risk ? Color.red : .yellow)
                        .help(issues.description)
                        .accessibilityLabel(issues.description)
                }
                Spacer(minLength: 0)
                if isHovered, viewModel.canPlan(on: day.date) {
                    Button("Plan Workout", systemImage: "plus") { plan() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Plan a workout on this day")
                }
            }
            // As high with the button as without.
            .frame(height: 22 * textScale)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(day.races) { race in
                        MonthRaceView(viewModel: viewModel, race: race, day: day.date, drag: $drag)
                    }
                    ForEach(day.entries) { entry in
                        MonthEntryView(viewModel: viewModel, entry: entry, day: day.date, drag: $drag)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Kept to the day: a background otherwise runs on under the sidebars beside the calendar.
        .background(
            isTargeted ? Color.accentColor.opacity(0.15)
                : isSelected ? Color.accentColor.opacity(0.22)
                : day.isInMonth ? .clear : Color.secondary.opacity(0.06),
            ignoresSafeAreaEdges: []
        )
        // A day of the issue picked in the sidebar (MAC-109).
        .overlay {
            if let mark = viewModel.issueMark(on: day.date) {
                Rectangle().fill(mark.tintColor.opacity(0.1))
                    .overlay(Rectangle().strokeBorder(mark.tintColor, lineWidth: 2))
                    .allowsHitTesting(false)
            }
        }
        // The day a workout is being chosen for.
        .overlay {
            if viewModel.isPlanningDay(day.date) {
                Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { select() }
        .contextMenu {
            Button("Plan Workout…") { plan() }
                .disabled(!viewModel.canPlan(on: day.date))
            Button("New Race") { newRace() }
                .disabled(!viewModel.canPlan(on: day.date))
        }
        .onDrop(of: [.plainText], delegate: PlanDropDelegate(
            viewModel: viewModel, day: day.date, drag: drag, isTargeted: $isTargeted
        ))
    }

    private func plan() {
        viewModel.startPlanning(on: day.date)
    }

    private func newRace() {
        Task { await viewModel.newRace(on: day.date) }
    }
}

/// A day as a drop target. A `DropDelegate` rather than `dropDestination`, which always shows the copy
/// cursor: a plain drag of a plan moves, and shows no "+"; Option copies, and shows it, as does planning a
/// workout from the library.
private struct PlanDropDelegate: DropDelegate {
    let viewModel: MonthCalendarViewModel
    let day: Date
    let drag: CalendarDrag?
    @Binding var isTargeted: Bool

    private var wantsCopy: Bool { NSEvent.modifierFlags.contains(.option) }

    private var operation: DropOperation {
        guard let drag else { return .forbidden }
        return switch viewModel.dropAction(drag, to: day, wantsCopy: wantsCopy) {
        case .move: .move
        case .copy: .copy
        case nil: .forbidden
        }
    }

    func dropEntered(info: DropInfo) {
        isTargeted = operation != .forbidden
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: operation)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        // Read now: the key can be let go before the dragged text has arrived.
        let copies = wantsCopy
        guard operation != .forbidden, let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let dropped = text.flatMap(CalendarDrag.init(text:)) else { return }
            Task { @MainActor in await viewModel.drop(dropped, on: day, wantsCopy: copies) }
        }
        return true
    }
}

/// A race on a day: its priority and name. Selected, and dragged to move it, like a workout.
private struct MonthRaceView: View {
    @Environment(\.textScale) private var textScale
    let viewModel: MonthCalendarViewModel
    let race: Race
    let day: Date
    @Binding var drag: CalendarDrag?

    private var isSelected: Bool { viewModel.selectedRaceID == race.id }

    var body: some View {
        HStack(spacing: MonthCard.badgeSpacing) {
            SportBadge(symbolName: "flag.checkered", kind: .done, diameter: MonthCard.badgeSize * textScale)
            Text(race.name).appFont(.body.bold()).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: race.priority.markerSymbolName).accessibilityHidden(true)
        }
        .cardStyle(.filled, size: .compact)
        .overlay { MonthCard.selection(isSelected) }
        .onTapGesture { select() }
        .onDrag {
            let dragged = CalendarDrag.race(race.id)
            drag = dragged
            return NSItemProvider(object: dragged.text as NSString)
        }
        .contextMenu {
            Button("Show Details") { select() }
            Divider()
            moveButton("Move a Day Later", days: 1)
            moveButton("Move a Week Later", days: 7)
            Divider()
            Button("Delete", role: .destructive) { Task { await viewModel.delete(raceID: race.id) } }
        }
        .help(race.name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(race.priority.displayName) race: \(race.name)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }

    private func select() {
        viewModel.select(raceID: race.id)
    }

    private func moveButton(_ title: LocalizedStringKey, days: Int) -> some View {
        let target = viewModel.calendar.date(byAdding: .day, value: days, to: day) ?? day
        return Button(title) { Task { await viewModel.move(raceID: race.id, to: target) } }
            .disabled(!viewModel.canMove(raceID: race.id, to: target))
    }
}

/// One workout on a day.
private struct MonthEntryView: View {
    @Environment(\.textScale) private var textScale
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    let day: Date
    @Binding var drag: CalendarDrag?

    private var isSelected: Bool { viewModel.isSelected(entry) }

    var body: some View {
        if entry.isDraggable, let planID = entry.planID {
            chip.onDrag {
                let dragged = CalendarDrag.plan(planID)
                drag = dragged
                return NSItemProvider(object: dragged.text as NSString)
            }
        } else {
            chip
        }
    }

    private var chip: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: MonthCard.badgeSpacing) {
                badge
                // In a narrow day the name is cut short, so that the time of day stays on its line.
                title.lineLimit(1)
                Spacer(minLength: 0)
                time.layoutPriority(1)
            }
            if !entry.cardFigures.isEmpty {
                WorkoutFigures(
                    figures: entry.cardFigures, planned: entry.plannedCardFigures,
                    isColored: entry.status.isFigureColored, indent: MonthCard.badgeSize * textScale + MonthCard.badgeSpacing,
                    size: .compact
                )
                .foregroundStyle(.secondary)
            }
            if let note = entry.status.note {
                Text(note)
                    .appFont(.callout.weight(.semibold))
                    .foregroundStyle(entry.status == .missed ? .secondary : .primary)
                    .lineLimit(2)
            }
        }
        .cardStyle(entry.status.cardKind, size: .compact)
        .overlay { MonthCard.selection(isSelected) }
        .onTapGesture { select() }
        .contextMenu { menu }
        // The name can be cut short.
        .help(entry.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.cardAccessibilityLabel)
        // Planned and completed differ only in looks.
        .accessibilityValue(entry.status.spokenValue)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }

    private var badge: some View {
        SportBadge(
            symbolName: entry.symbolName, kind: entry.status.badgeKind, tint: entry.intensity?.tint,
            diameter: MonthCard.badgeSize * textScale
        )
    }

    private var title: some View {
        Text(entry.title)
            .appFont(.body.bold())
            .foregroundStyle(entry.status == .missed ? .secondary : .primary)
    }

    /// When a done workout started.
    @ViewBuilder private var time: some View {
        if let start = entry.start {
            Text(start, format: Date.FormatStyle(calendar: viewModel.calendar, timeZone: viewModel.calendar.timeZone)
                .hour().minute())
                .appFont(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// The details, and moving and copying without a drag, for the keyboard and VoiceOver.
    @ViewBuilder private var menu: some View {
        Button("Show Details") { select() }
        // A course of a done workout's track (IOS-164); one without a route says so.
        if entry.status == .completed {
            Button("Save as Course") { Task { await viewModel.saveCourse(fromActivityID: entry.id, named: entry.title) } }
                .disabled(viewModel.courses.isImporting)
        }
        if let planID = entry.planID {
            Divider()
            moveButton("Move to Today", planID: planID, to: .now, copies: false)
            moveButton("Move a Day Later", planID: planID, to: later(1), copies: false)
            moveButton("Move a Week Later", planID: planID, to: later(7), copies: false)
            moveButton("Plan Again a Week Later", planID: planID, to: later(7), copies: true)
            if viewModel.canEdit(entry) {
                Divider()
                Button("Delete", role: .destructive) { Task { await viewModel.delete(planID: planID) } }
            }
        }
    }

    private func select() {
        viewModel.select(entry)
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

/// A week's totals: what is still planned, what was done, and what hasn't been uploaded yet. A click
/// selects the week's days.
private struct WeekTotalsView: View {
    let week: MonthCalendarViewModel.Week
    let isSelected: Bool
    /// What a click does, for the tooltip and VoiceOver.
    let hint: String
    let select: () -> Void

    private var isEmpty: Bool { week.completed.count == 0 && week.planned.count == 0 && !week.isIncomplete }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isEmpty {
                // Something for VoiceOver to land on.
                Color.clear.frame(height: 1).accessibilityLabel("No workouts")
            }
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
                .appFont(.body.weight(.semibold))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Kept to the column: a background otherwise runs on under the inspector.
        .background(isSelected ? Color.accentColor.opacity(0.22) : .clear, ignoresSafeAreaEdges: [])
        .contentShape(Rectangle())
        .onTapGesture { select() }
        .help(hint)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }

    private func totals(_ label: String, _ totals: MonthCalendarViewModel.Totals) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(label) (\(totals.count))").appFont(.body.weight(.semibold))
            let figures = MonthCalendarFormat.figures(duration: totals.duration, distanceMeters: totals.distanceMeters)
            Text(figures)
                .accessibilityLabel(EstimateMarker.spoken(figures, isEstimated: totals.isEstimated))
                .appFont(.body)
                .foregroundStyle(.secondary)
        }
    }
}

extension MonthCalendarViewModel.Entry {
    var figures: String {
        MonthCalendarFormat.figures(duration: duration, distanceMeters: distanceMeters)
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

    var cardKind: CardStyle.Kind {
        switch self {
        case .completed, .doneNotUploaded: .filled
        case .planned: .planned
        case .missed: .missed
        }
    }

    var badgeKind: SportBadge.Kind {
        switch self {
        case .completed, .doneNotUploaded: .done
        case .planned: .planned
        case .missed: .missed
        }
    }

    /// Only what was done and what is still to do is in colour: a missed plan never happened, and of a workout
    /// not uploaded the figures shown are the plan's.
    var isFigureColored: Bool { self == .completed || self == .planned }
}

/// What the calendar's workout and race cards share.
private enum MonthCard {
    static let badgeSize: CGFloat = 22
    /// Between the badge and the name beside it.
    static let badgeSpacing: CGFloat = 6

    @ViewBuilder static func selection(_ isSelected: Bool) -> some View {
        if isSelected {
            RoundedRectangle(cornerRadius: CardStyle.Size.compact.cornerRadius, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
        }
    }
}

extension MonthCalendarViewModel.Entry {
    /// The card's figures, written as on the iPhone's cards.
    var cardFigures: WorkoutFigures.Row {
        .init(
            duration: duration.flatMap { $0 > 0 ? WorkoutCardStyle.durationText($0) : nil },
            distance: distanceMeters.flatMap { $0 > 0 ? WorkoutCardStyle.distanceText(meters: $0) : nil },
            climb: climbMeters.map { WorkoutCardStyle.ascentText(meters: $0) },
            load: Self.loadText(load)
        )
    }

    /// The linked plan's expected values, under the done ones.
    var plannedCardFigures: WorkoutFigures.Row? {
        guard let planned else { return nil }
        return .init(
            duration: planned.duration.map { WorkoutCardStyle.durationText($0) },
            distance: planned.distanceMeters.map { WorkoutCardStyle.distanceText(meters: $0) },
            load: Self.loadText(planned.load)
        )
    }

    /// The load as written, or `nil` when there is none or it rounds to nothing.
    private static func loadText(_ load: Double?) -> String? {
        WorkoutFigures.Row.shownLoad(load).map { $0.formatted(WorkoutCardStyle.loadFormat) }
    }

    /// The whole card in words: the figures and the badge's colour don't say what they are.
    var cardAccessibilityLabel: String {
        var parts = [title]
        if let duration, duration > 0 {
            parts.append(EstimateMarker.spoken(WorkoutCardStyle.spokenDuration(duration), isEstimated: isEstimated))
        }
        if let distanceMeters, distanceMeters > 0 {
            parts.append(EstimateMarker.spoken(WorkoutCardStyle.spokenDistance(meters: distanceMeters), isEstimated: isEstimated))
        }
        if let climbMeters { parts.append("climb " + WorkoutCardStyle.spokenAscent(meters: climbMeters)) }
        if let load = Self.loadText(load) { parts.append("load " + EstimateMarker.spoken(load, isEstimated: isLoadEstimated)) }
        if let planned {
            var expected: [String] = []
            if let duration = planned.duration {
                expected.append(EstimateMarker.spoken(
                    WorkoutCardStyle.spokenDuration(duration), isEstimated: planned.isDurationEstimated
                ))
            }
            if let distance = planned.distanceMeters {
                expected.append(EstimateMarker.spoken(
                    WorkoutCardStyle.spokenDistance(meters: distance), isEstimated: planned.isDistanceEstimated
                ))
            }
            if let load = Self.loadText(planned.load) {
                expected.append("load " + EstimateMarker.spoken(load, isEstimated: planned.isLoadEstimated))
            }
            if !expected.isEmpty { parts.append("planned " + expected.joined(separator: ", ")) }
        }
        if let intensity { parts.append(intensity.accessibilityDescription) }
        if let note = status.note { parts.append(note) }
        return parts.joined(separator: ", ")
    }
}
/// The questions and messages of the Courses side (IOS-159): deleting a course, and why a GPX file couldn't be added.
/// A modifier of its own, so that the calendar's body stays quick to type-check.
private struct CourseDialogs: ViewModifier {
    let viewModel: MonthCalendarViewModel

    func body(content: Content) -> some View {
        content
            // A done workout was copied (IOS-164): its route can be the copy's course.
            .confirmationDialog(
                "Use the route of “\(viewModel.routeCourseQuestion?.title ?? "")” as the course?",
                isPresented: Binding(
                    get: { viewModel.routeCourseQuestion != nil },
                    set: { if !$0 { viewModel.routeCourseQuestion = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Use Route as Course") { Task { await viewModel.useRouteAsCourse() } }
                Button("No Course", role: .cancel) { viewModel.routeCourseQuestion = nil }
            } message: {
                Text("The copy is then run the same way, with its map and elevation. The course is added to your Courses.")
            }
            .confirmationDialog(
                "Delete “\(viewModel.courseToDelete?.name ?? "")”?",
                isPresented: Binding(
                    get: { viewModel.courseToDelete != nil }, set: { if !$0 { viewModel.courseToDelete = nil } }
                ),
                titleVisibility: .visible, presenting: viewModel.courseToDelete
            ) { course in
                Button("Delete Course", role: .destructive) { Task { await viewModel.deleteCourse(course) } }
            } message: { _ in
                Text("It's taken off the planned workouts, races and workout templates that have it. This can't be undone.")
            }
            .alert(
                "Courses",
                isPresented: Binding(
                    get: { viewModel.courses.errorMessage != nil }, set: { if !$0 { viewModel.courses.errorMessage = nil } }
                ),
                presenting: viewModel.courses.errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
    }
}
#endif
