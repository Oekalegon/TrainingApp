import Foundation
import TrainingCore
#if canImport(WorkoutKit)
import TrainingWorkoutKit
#endif

/// Drives the "Create Planned Workout" sheet (MVP2-15): pick a ``WorkoutTemplate``, fill in its
/// parameters and venue (the sport is the template's) with a live expected-load preview, see non-blocking ``PlanEvaluator`` guardrail
/// warnings for the hypothetical addition, then save — which instantiates the template, checks it maps to a
/// WorkoutKit workout, and schedules it on the Watch if it's due within 7 days.
///
/// Also drives the same sheet in edit mode (MVP2-39, ``init(model:editing:templates:estimator:scheduler:)``):
/// an existing plan's date and expected-load override are editable, and so are its parameters and venue when its
/// workout was made from a template that still exists (MVP2-41); a workout may be shared by other plans, so a
/// change makes a new workout and repoints this plan at it, and ``save(asOf:)`` updates the plan in place —
/// rescheduling on WorkoutKit if the day moved or the workout changed. The workout can also be replaced by another
/// one picked from the ranked list of workouts for the day (``choose(_:)``, MVP5-156).
@Observable
@MainActor
public final class PlannedWorkoutSheetViewModel {
    private let model: TrainingModel
    private let estimator: any PlannedLoadEstimator
    /// `nil` on a platform without WorkoutKit (e.g. macOS, per `Package.swift`'s doc comment on why
    /// `TrainingAppKit` still declares that platform) or in a test that passed `nil` explicitly to
    /// avoid the real `WorkoutScheduler`, which requires a genuine app bundle context — see
    /// ``PlannedWorkoutScheduling``'s own doc comment — or while the athlete has turned sending to
    /// the Watch off (MVP2-118, `MicroCycleViewModel.plannedWorkoutScheduler`). `save(asOf:)` skips the validate/schedule step
    /// entirely when this is `nil`, rather than only skipping `schedule` — a plan that was never
    /// scheduled is a consistent, if incomplete, state to save, which ``WatchScheduleSync`` fills
    /// in later.
    private let scheduler: (any PlannedWorkoutScheduling)?
    /// Called after a save succeeds, so the Watch sync can run again (MVP2-55): the save schedules
    /// only this plan, and a sync already running may have read the store before it.
    @ObservationIgnored
    public var onPlansChanged: (@MainActor () -> Void)?
    /// The plan being edited, as it was when the sheet opened or as last saved from it; `nil` when creating a
    /// new one.
    private var editingPlan: PlannedActivity?
    /// The workout ``editingPlan`` schedules — `nil` when creating, or if that workout is no
    /// longer in the library (in which case editing is still allowed, just without a workout name,
    /// guardrail preview or WorkoutKit rescheduling).
    private var editedWorkout: StructuredWorkout?

    /// The template ``editedWorkout`` was instantiated from, when its ``StructuredWorkout/templateID``
    /// is set and that template still exists, archived or not (``TrainingModel/knownTemplates``) — what
    /// makes parameters editable in edit mode (MVP2-41). `nil` for a workout built by hand, created
    /// before templates were recorded on workouts, or whose template is gone.
    ///
    /// The template as it is now, not as it was when the plan was made (MVP2-140): changing a
    /// parameter instantiates the template's current blocks, so a plan made before the athlete
    /// edited the template takes its new structure. Recorded values the template no longer has fall
    /// back to its defaults.
    private var editedTemplate: WorkoutTemplate?
    /// ``editedWorkout``'s recorded parameter values (filled out with defaults), to detect whether the
    /// athlete changed any.
    private var originalParameterValues: [String: Double]
    /// ``editedWorkout``'s venue, to detect whether the athlete changed it.
    private var originalVenue: Venue?

    /// `true` when edit mode can change the workout's parameters (see ``editedTemplate``).
    public var canEditParameters: Bool { editedTemplate != nil }
    /// `true` when edit mode's workout was made from a template that no longer exists, e.g. one deleted
    /// on another device. A template deleted here while plans use it is archived instead (MVP2-142),
    /// so this is rare; the sheet words it differently from a workout built without a template.
    public var templateIsMissing: Bool { editedWorkout?.templateID != nil && editedTemplate == nil }
    /// The parameters edit mode offers, in the template's order — empty when ``canEditParameters`` is
    /// `false`.
    public var editableParameters: [WorkoutTemplateParameter] { editedTemplate?.parameters ?? [] }
    /// The kind of the template being planned or edited, which decides the steps of its sliders (MVP2-163).
    public var parameterKind: WorkoutKind? { (selectedTemplate ?? editedTemplate)?.kind }

    /// The values a parameter's slider offers (MVP2-163, MVP5-166): the grid for the template's kind, the range's ends and the
    /// default.
    public func sliderValues(of parameter: WorkoutTemplateParameter) -> [Double] {
        parameter.sliderValues(kind: parameterKind)
    }
    /// `true` when any parameter now differs from what the edited workout was built with.
    private var parametersChanged: Bool { editedTemplate != nil && parameterValues != originalParameterValues }
    /// `true` when the venue now differs from what the edited workout was built with; only a workout
    /// made from a template can change it.
    private var venueChanged: Bool { editedTemplate != nil && venue != originalVenue }
    /// Whether edit mode's name field differs from the workout's saved name. An emptied field
    /// keeps the saved name.
    private var nameChanged: Bool {
        guard let editedWorkout else { return false }
        return !workoutName.isEmpty && workoutName != editedWorkout.name
    }
    /// Whether saving an edit needs a new workout: a workout may be shared with other plans, so
    /// a new name or parameter value is never written into it.
    private var workoutNeedsReplacing: Bool { templateReplaced || parametersChanged || venueChanged || nameChanged }
    /// Whether the athlete picked another workout to replace the edited one (MVP5-156, ``choose(_:)``).
    private var templateReplaced = false

    /// Whether ``save(asOf:)`` has something to save: an edit always does (date/load/parameters); a new plan
    /// needs a template picked first. The sheet's save button follows this — keying it off
    /// ``selectedTemplate`` alone left edit mode, which has none, permanently disabled. Never while a GPX file is read
    /// for the Course row (IOS-158), whose course would be chosen after the save.
    public var canSave: Bool { !isImportingCourse && (isEditing || selectedTemplate != nil) }

    /// Whether an edit differs from what is saved, for a form that saves each change as it is made (MAC-104).
    var hasUnsavedChanges: Bool {
        guard let editingPlan else { return false }
        return workoutNeedsReplacing || date != editingPlan.date || loadOverride != editingPlan.expectedLoadOverride
            || courseID != editingPlan.courseID || testSegmentID != editingPlan.testSegmentID
            || PlannedActivity.normalizedNotes(notes) != editingPlan.notes
    }

    /// `true` when this view model edits an existing plan rather than creating one.
    public var isEditing: Bool { editingPlan != nil }
    /// The edited workout's name, shown read-only in edit mode.
    public var editedWorkoutName: String? { editedWorkout?.name }

    /// The templates offered in the picker: the built-in library and the athlete's own
    /// (``TrainingModel/libraryTemplates``), as of when the sheet opened.
    public let templates: [WorkoutTemplate]

    /// The day this workout is being planned for.
    public var date: Date {
        didSet {
            guard date != oldValue else { return }
            recomputeGuardrails()
        }
    }
    /// Manual override of the estimated load (``PlannedActivity/expectedLoadOverride``); `nil`
    /// means "use the estimate". Only editable in edit mode, where the sheet shows it.
    public var loadOverride: Double? {
        didSet {
            guard loadOverride != oldValue else { return }
            recomputeExpectedLoad()
            recomputeGuardrails()
        }
    }

    /// Whether ``expectedLoad`` is the estimator's figure (MVP2-8): `false` only
    /// while editing with ``loadOverride`` set, when it's the athlete's own target.
    public var isExpectedLoadEstimated: Bool {
        !(isEditing && loadOverride != nil)
    }
    public var selectedTemplate: WorkoutTemplate? {
        didSet {
            guard selectedTemplate?.id != oldValue?.id else { return }
            seedFromSelectedTemplate()
        }
    }
    /// Where the workout is done (MVP2-151), sent to the Watch so starting it doesn't ask "Indoor or
    /// Outdoor?". Creating, it starts as the template's default for the athlete
    /// (``WorkoutTemplate/defaultVenue(for:)``) whenever a template is picked; editing, as the
    /// workout's own. `nil` for a sport without venues.
    public var venue: Venue?
    /// The workout's sport: the template's, which the plan inherits and can't change; `nil` before a
    /// template is picked.
    public var sport: Sport? { template?.sport ?? editedWorkout?.sport }
    private var template: WorkoutTemplate? { selectedTemplate ?? editedTemplate }
    /// The venues the template allows, as the picker's options; empty for a sport without venue variants.
    public var venueChoices: [Venue] { template?.venueChoices ?? [] }
    /// The venue picker's options: ``venueChoices``, plus the current ``venue`` when it isn't one of them
    /// (a plan made before venues, or an open "outdoors" from a template), so the picker never shows an
    /// empty selection.
    public var venueOptions: [Venue] {
        guard let venue, !venueChoices.contains(venue) else { return venueChoices }
        return [venue] + venueChoices
    }
    /// Whether the template fixes the venue (a track session is outdoors), so the sheet shows it but
    /// doesn't offer a choice.
    public var isVenueFixed: Bool { venueChoices.count <= 1 }
    /// Whether the sheet shows a venue picker: there's a choice.
    public var offersVenueChoice: Bool { !isVenueFixed }
    /// The workout's name. When creating, it starts as the template's generated title (MVP2-110,
    /// e.g. "40min Easy Run") and follows ``parameterValues`` until the athlete edits it by hand,
    /// after which it is theirs until another template is picked. When editing, it starts as the
    /// saved name, and follows ``parameterValues`` only if that is still the generated title.
    public var workoutName: String = "" {
        didSet {
            // The view's TextField writes here directly; our own writes set `generatedTitle` first.
            // A comparison, not a one-way latch: typing back to the generated title resumes following.
            nameIsCustomized = workoutName != generatedTitle
        }
    }
    /// How distances are written in a generated title; defaults to the device's measurement system.
    public var distanceSystem: DistanceSystem = Locale.current.measurementSystem == .metric ? .metric : .imperial {
        didSet { if distanceSystem != oldValue { refreshGeneratedTitle() } }
    }
    @ObservationIgnored private var generatedTitle = ""
    @ObservationIgnored private var nameIsCustomized = false
    /// Parameter key to value, seeded from each parameter's `defaultValue` when a template is
    /// selected. Not private(set): the sheet's sliders/steppers write through
    /// ``setParameterValue(_:forKey:)`` instead, which also triggers both live recomputations.
    public private(set) var parameterValues: [String: Double] = [:]

    /// The instantiated workout's estimated load, recomputed on every parameter change — `nil`
    /// before a template is picked, or if `selectedTemplate` itself is malformed (an undeclared
    /// parameter reference), which the UI has no way to cause through its own controls but is
    /// handled defensively rather than crashing.
    public private(set) var expectedLoad: TrainingLoad?
    /// Non-blocking guardrail findings for the hypothetical addition, from running it through
    /// ``PlanEvaluator`` without ever touching the store. Empty (not an error state) whenever
    /// nothing has been evaluated yet or there's genuinely nothing to flag.
    public private(set) var guardrailFindings: [PlanFinding] = []
    /// The raw per-day CTL/ATL/TSB/ATL-CTL-ratio/warmup values the projection actually produced,
    /// rather than an interpretation of them: this view model has repeatedly guessed wrong at *why*
    /// a particular finding did or didn't fire (missing-athlete-profile, then "not enough history",
    /// then a specific risk/warning pair that didn't reproduce with assumed numbers — see git
    /// history), so it surfaces the numbers themselves and leaves reading them to whoever's looking.
    /// Always populated once a template is selected (not just when ``guardrailFindings`` is empty)
    /// so "what would tomorrow's TSB/ratio be" is directly checkable rather than asked about. `nil`
    /// before the sheet's first recompute.
    public private(set) var guardrailDiagnostic: String?
    /// The runs done before the projection starts, for the longest-run rule (MVP5-140), read from the store once for the
    /// look-back before that day (``loadRecentRunsIfNeeded(from:before:)``); `nil` until read.
    private var recentRuns: (range: Range<Date>, items: [ActivityListItem])?
    /// The read of ``recentRuns`` in flight; ``waitForGuardrailRecompute()`` awaits it.
    @ObservationIgnored private var recentRunsLoad: Task<Void, Never>?
    /// Set when ``save(asOf:)`` fails — a WorkoutKit mapping error (unsupported activity/goal/alert) or
    /// a store failure. The sheet shows this as a blocking alert, distinct from the non-blocking
    /// ``guardrailFindings``.
    public private(set) var saveError: String?
    public private(set) var isSaving = false

    /// The plan's course (IOS-158): its own, never the one it shows from its template or a race on its day
    /// (``inheritedCourse``); ``PlannedActivity/noCourseID`` for none despite those. A course changes no load,
    /// so saving only it schedules nothing.
    public var courseID: UUID?
    /// The plan's own test segment (TRN-67): `nil` to follow its template's (``inheritedTestSegmentID``), or
    /// ``PlannedActivity/noCourseID`` for none. Choose it through ``chooseTestSegment(_:)``.
    public var testSegmentID: UUID?
    /// The plan's instructions for the day (KIT-37), as typed; saved trimmed, and as none when blank. Notes change no
    /// load, so saving only them schedules nothing.
    public var notes: String = ""
    /// Whether a GPX file is being read for ``importCourse(from:asOf:)``.
    public private(set) var isImportingCourse = false
    /// The courses to choose from.
    public var courses: [CourseSummary] { model.courses }

    /// What the plan is run on while ``courseID`` is `nil` (TRN-56): the default of the picked template, or else the
    /// course of a race on ``date``, as ``TrainingModel/courseID(for:calendar:)`` decides.
    var inheritedCourse: InheritedCourse? {
        // The workout's own template id too: one the sheet doesn't offer still has its default.
        if let id = (selectedTemplate?.id ?? editedWorkout?.templateID).flatMap({ model.templateCourseDefaults[$0] }) {
            return InheritedCourse(courseID: id, source: .template)
        }
        // A workout no template made, so that only the day's race can give a course.
        let onTheDay = PlannedActivity(workoutID: UUID(), date: date)
        return model.courseID(for: onTheDay, calendar: athleteCalendar).map { InheritedCourse(courseID: $0, source: .race) }
    }

    /// The template the workout is made from: the picked one, or the edited workout's.
    private var workoutTemplateID: UUID? { selectedTemplate?.id ?? editedWorkout?.templateID }

    /// The default test segment of the workout's template, which the plan runs while ``testSegmentID`` is `nil`.
    var inheritedTestSegmentID: UUID? {
        workoutTemplateID.flatMap { model.templateTestSegments[$0] }
    }

    /// Whether the form has the Test Segment rows: for a performance test, and for any plan that already has a segment.
    var showsTestSegment: Bool {
        (selectedTemplate ?? editedTemplate)?.kind == .test || testSegmentID != nil || inheritedTestSegmentID != nil
    }

    /// The course the workout is run on: its own, or else the one it follows.
    var effectiveCourseID: UUID? {
        if let courseID { return courseID == PlannedActivity.noCourseID ? nil : courseID }
        return inheritedCourse?.courseID
    }

    /// The model the Test Segment rows read courses from.
    var trainingModel: TrainingModel { model }

    /// Chooses the plan's course, unless it doesn't contain the plan's own test segment (TRN-67); then
    /// ``courseImportError`` says so and the course stays. A segment followed from the template doesn't stop it: the
    /// row warns instead.
    ///
    /// - Returns: Whether the course was chosen.
    @discardableResult
    func chooseCourse(_ id: UUID?) async -> Bool {
        if await TestSegmentText.warning(segmentID: testSegmentID, courseID: id, model: model) != nil {
            courseImportError = TestSegmentText.courseRefused
            return false
        }
        courseID = id
        return true
    }

    /// Chooses the plan's test segment. One that isn't part of the course is allowed, since the course may be chosen
    /// next; the row warns.
    func chooseTestSegment(_ id: UUID?) {
        testSegmentID = id
    }

    /// Why the last GPX file couldn't be added, for the Course row's alert.
    public var courseImportError: String?

    /// Reads the GPX file at `url`, adds its course to the Courses list and chooses it; ``courseImportError`` says why
    /// not.
    ///
    /// - Returns: Whether a course was added and chosen.
    @discardableResult
    public func importCourse(from url: URL, asOf now: Date = .now) async -> Bool {
        guard !isImportingCourse else { return false }
        isImportingCourse = true
        defer { isImportingCourse = false }
        do {
            let id = try await CoursesViewModel.importCourse(from: url, into: model, asOf: now).id
            return await chooseCourse(id)
        } catch {
            courseImportError = CoursesViewModel.importErrorText(error)
            return false
        }
    }
    /// The plan the last successful ``save(asOf:)`` of a new workout added, for a caller that goes on to
    /// show it (MAC-104).
    @ObservationIgnored private(set) var savedPlanID: UUID?

    /// ``guardrailFindings`` collapsed into one row per contiguous run of the same rule, for
    /// display. `PlanEvaluator` emits a separate finding for every day a rule stays in breach, so a
    /// single sustained excursion (e.g. TSB taking 6 days to recover after a big addition) would
    /// otherwise read as 6 near-identical rows saying the same thing. Sorted worst-severity first,
    /// then by earliest day.
    public var guardrailSummaries: [GuardrailSummary] {
        let calendar = athleteCalendar
        var summaries: [GuardrailSummary] = []
        struct Group: Hashable {
            let rule: PlanRule
            let message: String?
        }
        // The running days can be broken in several ways on one day, so each way is its own row.
        let groups = Dictionary(grouping: guardrailFindings) {
            Group(rule: $0.rule, message: $0.rule == .weekdayPreference ? PlanIssue.weekdayTitle(subject: $0.subject) : nil)
        }
        for (group, findings) in groups {
            let sorted = findings.sorted { $0.day < $1.day }
            var runStart = sorted.startIndex
            for index in sorted.indices {
                let nextDayInRun = calendar.date(byAdding: .day, value: 1, to: sorted[index].day)
                let isRunBoundary = index == sorted.index(before: sorted.endIndex)
                    || nextDayInRun != sorted[index + 1].day
                guard isRunBoundary else { continue }
                let run = sorted[runStart...index]
                summaries.append(
                    GuardrailSummary(
                        rule: group.rule,
                        message: group.message,
                        severity: run.contains { $0.severity == .risk } ? .risk
                            : run.contains { $0.severity == .warning } ? .warning : .info,
                        firstDay: run.first!.day,
                        lastDay: run.last!.day,
                        dayCount: run.count
                    )
                )
                runStart = index + 1
            }
        }
        return summaries.sorted {
            $0.severity != $1.severity ? $0.severity.isMoreSevere(than: $1.severity) : $0.firstDay < $1.firstDay
        }
    }

    /// Creates a planned-workout sheet view model.
    ///
    /// - Parameters:
    ///   - model: The training model to save the instantiated workout/plan into.
    ///   - date: The day this workout is being planned for; defaults to `.now`'s calendar day.
    ///   - templates: The templates offered in the picker; defaults to ``TrainingModel/libraryTemplates``.
    ///   - estimator: Estimates ``expectedLoad`` from a step's target intensity; defaults to the
    ///     same ``TRIMPPlanEstimator`` `TrainingModel` itself uses, so the preview agrees with what
    ///     the fitness chart will show once this workout is scheduled.
    ///   - scheduler: Validates the instantiated workout and schedules it on WorkoutKit; defaults to a real
    ///     `WorkoutKitBridge` where available, `nil` otherwise. `MicroCycleViewModel` passes `nil` while
    ///     sending to the Watch is turned off (MVP2-118). Tests pass `nil` explicitly to skip
    ///     WorkoutKit entirely, since the real bridge's `schedule` crashes outside a genuine app
    ///     bundle context.
    public init(
        model: TrainingModel,
        date: Date = .now,
        templates: [WorkoutTemplate]? = nil,
        estimator: any PlannedLoadEstimator = TRIMPPlanEstimator(),
        scheduler: (any PlannedWorkoutScheduling)? = PlannedWorkoutSchedulers.live
    ) {
        self.model = model
        self.date = date
        self.templates = templates ?? model.libraryTemplates
        self.estimator = estimator
        self.scheduler = scheduler
        self.editingPlan = nil
        self.editedWorkout = nil
        self.editedTemplate = nil
        self.originalParameterValues = [:]
        self.originalVenue = nil
    }

    /// Creates a view model that edits `plan` in place (MVP2-39).
    ///
    /// - Parameters:
    ///   - model: The training model the plan lives in.
    ///   - plan: The plan to edit; its date and ``PlannedActivity/expectedLoadOverride`` seed
    ///     ``date``/``loadOverride``.
    ///   - templates/estimator/scheduler: As for ``init(model:date:templates:estimator:scheduler:)``,
    ///     except that `templates` defaults to ``TrainingModel/knownTemplates``, so a plan made from
    ///     an archived template can still edit its parameters.
    public init(
        model: TrainingModel,
        editing plan: PlannedActivity,
        templates: [WorkoutTemplate]? = nil,
        estimator: any PlannedLoadEstimator = TRIMPPlanEstimator(),
        scheduler: (any PlannedWorkoutScheduling)? = PlannedWorkoutSchedulers.live
    ) {
        self.model = model
        self.date = plan.date
        self.loadOverride = plan.expectedLoadOverride
        let templates = templates ?? model.knownTemplates
        self.templates = templates
        self.estimator = estimator
        self.scheduler = scheduler
        self.editingPlan = plan
        self.courseID = plan.courseID
        self.testSegmentID = plan.testSegmentID
        self.notes = plan.notes ?? ""
        let workout = model.workouts.first { $0.id == plan.workoutID }
        self.editedWorkout = workout
        let template = workout?.templateID.flatMap { id in templates.first { $0.id == id } }
        self.editedTemplate = template
        if let template {
            // Recorded values, with any parameter the template gained since filled in from its default.
            let recorded = workout?.parameterValues ?? [:]
            let values = Dictionary(uniqueKeysWithValues: template.parameters.map { ($0.key, recorded[$0.key] ?? $0.defaultValue) })
            self.originalParameterValues = values
            self.parameterValues = values
        } else {
            self.originalParameterValues = [:]
        }
        self.originalVenue = workout?.venue
        self.venue = workout?.venue
        // The saved name counts as the default title, still followed by the parameters, only if it
        // is exactly what the template would generate at the recorded values.
        workoutName = workout?.name ?? ""
        if let template {
            generatedTitle = template.defaultTitle(values: parameterValues, distanceSystem: distanceSystem)
        }
        nameIsCustomized = workoutName != generatedTitle
        recomputeExpectedLoad()
        recomputeGuardrails()
    }

    /// Whether the sheet can replace the workout it edits with another (MVP5-156): it edits a plan whose workout is in the library.
    public var canReplaceWorkout: Bool { isEditing && editedWorkout != nil }

    /// The ranked list of workouts for this sheet's day (MVP5-156): when creating, to pick the workout from; when
    /// editing, to replace the plan's workout, with that workout's load as the target.
    func makeSuggestions() -> WorkoutSuggestionsViewModel {
        WorkoutSuggestionsViewModel(model: model, day: date, replacing: editingPlan)
    }

    /// Takes the workout the athlete picked from the ranked list (MVP5-156): its template and parameter values.
    ///
    /// The values are kept exactly as ranked, not moved onto the slider's notches: they are on ``ParameterGrid``, and the load and
    /// form the list showed are those of exactly these values. Moving a slider afterwards snaps as usual.
    ///
    /// Creating, that is the same as picking the template and setting its parameters by hand. Editing, the plan's
    /// workout is replaced: saving instantiates the picked template and repoints this plan at the new workout,
    /// as for a parameter change (``saveEdit(of:asOf:)``), and the plan's own load override, which belonged to the old
    /// workout, is dropped.
    ///
    /// - Parameter ranked: The workout picked from ``WorkoutSuggestionsViewModel``.
    public func choose(_ ranked: RankedWorkout) {
        if isEditing {
            guard canReplaceWorkout else { return }
            editedTemplate = ranked.template
            templateReplaced = true
            loadOverride = nil
            venue = ranked.template.defaultVenue(for: model.athlete)
            parameterValues = Dictionary(uniqueKeysWithValues: ranked.template.parameters.map {
                ($0.key, ranked.values[$0.key] ?? $0.defaultValue)
            })
            nameIsCustomized = false
        } else {
            selectedTemplate = ranked.template
            for parameter in ranked.template.parameters {
                if let value = ranked.values[parameter.key] { parameterValues[parameter.key] = value }
            }
        }
        refreshGeneratedTitle()
        recomputeExpectedLoad()
        recomputeGuardrails()
    }

    /// Writes one parameter's value and recomputes ``expectedLoad``/``guardrailFindings``. The
    /// sheet's controls call this rather than mutating ``parameterValues`` directly, since a plain
    /// dictionary write wouldn't trigger the guardrail simulation.
    ///
    /// A value inside the parameter's range is moved onto its nearest notch
    /// (``WorkoutTemplateParameter/snapped(_:kind:)``), whoever sends it: the slider already steps, but a rest
    /// of 94.3 seconds would still reach the workout from any other control. A value outside the range
    /// (which no slider can produce, for example a plan made elsewhere with a longer run than the
    /// template's range) is kept as given rather than silently clamped.
    public func setParameterValue(_ value: Double, forKey key: String) {
        let parameter = (selectedTemplate ?? editedTemplate)?.parameters.first { $0.key == key }
        if let parameter, parameter.sliderRange.contains(value) {
            parameterValues[key] = parameter.snapped(value, kind: parameterKind)
        } else {
            parameterValues[key] = value
        }
        refreshGeneratedTitle()
        recomputeExpectedLoad()
        recomputeGuardrails()
    }

    /// `template` instantiated with the current values and venue.
    private func instantiate(_ template: WorkoutTemplate, name: String) throws -> StructuredWorkout {
        try template.instantiate(name: name, venue: venue, values: parameterValues)
    }

    private func seedFromSelectedTemplate() {
        guard let selectedTemplate else {
            parameterValues = [:]
            venue = nil
            nameIsCustomized = false
            generatedTitle = ""
            workoutName = ""
            expectedLoad = nil
            guardrailFindings = []
            guardrailDiagnostic = nil
            return
        }
        // A new plan starts on a notch of each slider (a template's default can be off one, such as an
        // athlete's own 10 minutes in a 7.5 to 20 minute range), so the label and the thumb agree.
        // Editing an existing plan keeps the values it was made with.
        parameterValues = Dictionary(
            uniqueKeysWithValues: selectedTemplate.parameters.map { ($0.key, $0.snapped($0.defaultValue, kind: selectedTemplate.kind)) }
        )
        venue = selectedTemplate.defaultVenue(for: model.athlete)
        nameIsCustomized = false
        refreshGeneratedTitle()
        recomputeExpectedLoad()
        recomputeGuardrails()
    }

    /// Brings the generated title up to date with the current values, and writes it to
    /// ``workoutName`` unless the athlete has edited the name. The title is tracked even while the
    /// name is custom, so typing the name back to it (see ``workoutName``) resumes following.
    private func refreshGeneratedTitle() {
        guard let template = selectedTemplate ?? editedTemplate else { return }
        generatedTitle = template.defaultTitle(values: parameterValues, distanceSystem: distanceSystem)
        if !nameIsCustomized { workoutName = generatedTitle }
    }

    /// The name to save: what's in the field, or the generated title if the athlete cleared it (so
    /// an emptied field doesn't fall back to the bare template name).
    private func nameToSave(for template: WorkoutTemplate) -> String {
        workoutName.isEmpty
            ? template.defaultTitle(values: parameterValues, distanceSystem: distanceSystem)
            : workoutName
    }

    /// The workout edit mode currently shows/projects: ``editedWorkout`` untouched, or — once a
    /// parameter or the name changed — a fresh workout with the new values and name (instantiated
    /// from ``editedTemplate``, or a renamed copy for one without a template), which is also what
    /// ``saveEdit(of:asOf:)`` persists. `nil` outside edit mode or when the workout is gone.
    private func effectiveEditedWorkout() -> StructuredWorkout? {
        guard let editedWorkout else { return nil }
        guard workoutNeedsReplacing else { return editedWorkout }
        let name = workoutName.isEmpty ? editedWorkout.name : workoutName
        if templateReplaced || parametersChanged || venueChanged {
            // A malformed template (not reachable from the UI) leaves the workout untouched, name
            // change included.
            guard let editedTemplate,
                  let instantiated = try? instantiate(editedTemplate, name: name)
            else { return editedWorkout }
            return instantiated
        }
        // Renamed only: the same steps under a new identity.
        return StructuredWorkout(
            name: name, sport: editedWorkout.sport, venue: editedWorkout.venue, blocks: editedWorkout.blocks,
            templateID: editedWorkout.templateID, parameterValues: editedWorkout.parameterValues
        )
    }

    private func recomputeExpectedLoad() {
        if editingPlan != nil, let editedWorkout = effectiveEditedWorkout() {
            var load = estimator.estimatedLoad(for: editedWorkout, athlete: model.athlete)
            if let loadOverride {
                load.value = loadOverride
            }
            expectedLoad = load
            return
        }
        guard editingPlan == nil, let selectedTemplate else {
            expectedLoad = nil
            return
        }
        expectedLoad = try? selectedTemplate.expectedLoad(
            values: parameterValues, estimator: estimator, athlete: model.athlete
        )
    }

    /// How far past `date` a finding is still shown as caused by this addition — a finding further
    /// out than this is either unrelated day-to-day noise or a pre-existing condition this single
    /// workout can't meaningfully be blamed for.
    private static let guardrailLookaheadDays = 14

    /// Projects the hypothetical addition forward and checks it with ``PlanEvaluator`` — never
    /// touches the store, purely in-memory over data already loaded on `model`.
    ///
    /// Seeded from ``TrainingModel/metrics``'s own entry for the most recent real day before
    /// `date`, rather than recomputing CTL/ATL from scratch over some fetched window: an earlier
    /// version built a from-scratch `PlanSandbox` simulation over the last ~90 days, but that
    /// engine always calls `FitnessMetricsCalculator.metrics(seed: nil)` — meaning "warming up"
    /// was just "fewer than 42 days into *that particular snapshot*", completely disconnected from
    /// the athlete's actual training history and from the size of the addition being tested (an
    /// entry's warmup status never depended on its own load, only its position in the array) — so
    /// every projected day kept reading as warming up regardless of how large a workout was added,
    /// permanently suppressing every cycle-free guardrail rule. `model.metrics` is already
    /// seeded/cache-backed from the athlete's true history, so continuing from its last real day
    /// carries genuine CTL/ATL forward instead of restarting cold.
    private func recomputeGuardrails() {
        let workout: StructuredWorkout
        let plan: PlannedActivity
        if let editingPlan {
            // Edit mode: project the plan as it would be after saving (new date/override), with the
            // original left out of `otherPlans` below so it isn't counted twice.
            guard let editedWorkout = effectiveEditedWorkout() else {
                guardrailFindings = []
                guardrailDiagnostic = nil
                return
            }
            workout = editedWorkout
            var edited = editingPlan
            edited.workoutID = editedWorkout.id
            edited.date = date
            edited.expectedLoadOverride = loadOverride
            plan = edited
        } else {
            guard let selectedTemplate, let instantiated = try? instantiate(selectedTemplate, name: nameToSave(for: selectedTemplate)) else {
                guardrailFindings = []
                guardrailDiagnostic = nil
                return
            }
            workout = instantiated
            plan = PlannedActivity(workoutID: workout.id, date: date)
        }
        let calendar = athleteCalendar
        let startOfDay = calendar.startOfDay(for: date)
        let displayRange = Self.displayRange(around: date, calendar: calendar)

        let seedEntry = model.metrics.last { $0.day < startOfDay }
        let seed: (ctl: Double, atl: Double)? = seedEntry.map { ($0.ctl, $0.atl) }
        let seriesStart = seedEntry.flatMap { calendar.date(byAdding: .day, value: 1, to: $0.day) } ?? startOfDay

        // Every other already-planned activity in the projected window too, so the projection
        // reflects the whole plan this addition is joining rather than just this one workout in
        // isolation -- `model.plans`/`model.workouts` are whatever's already loaded, no store hit.
        let otherPlans = model.plans.filter {
            $0.id != plan.id && $0.date >= seriesStart && $0.date <= displayRange.upperBound
        }
        // Races landing inside the projected window, so `PlanEvaluator`'s race-day TSB rule
        // (MVP2-18) can actually fire against this hypothetical addition — `model.races` is
        // whatever's already loaded, no store hit, same as `model.plans`/`model.workouts` above.
        let relevantRaces = model.races.filter {
            $0.date >= seriesStart && $0.date <= displayRange.upperBound
        }
        // Built by hand rather than via `DailyLoadSeries.days(today:)`: that method's `today` is
        // simultaneously "how far the series extends" *and* the actual/planned boundary ("before
        // today, only logged activities count -- a plan with nothing logged contributes 0"). Every
        // day in this projection is, by construction, still in the future (past dates are disabled
        // from opening this sheet at all), so there's no "boundary" to speak of -- passing either
        // `date` or `displayRange.upperBound` for `today` gets one of the two roles wrong: the
        // former truncates the series the moment nothing else is scheduled past `date`, the latter
        // (an earlier version of this method) silently zeroed the new workout's own load on every
        // day except the last, since everything before it read as "already happened, nothing
        // logged". A plain day-by-day loop over resolved plan loads has neither problem.
        // The workout itself is dropped from `model.workouts` before re-adding it: in edit mode it's
        // already in the library, and `uniqueKeysWithValues` traps on a duplicate id.
        let workoutsByID = Dictionary(
            uniqueKeysWithValues: (model.workouts.filter { $0.id != workout.id } + [workout]).map { ($0.id, $0) }
        )
        var loadByDay: [Date: Double] = [:]
        for scheduledPlan in otherPlans + [plan] {
            guard let scheduledWorkout = workoutsByID[scheduledPlan.workoutID] else { continue }
            let load = scheduledPlan.expectedLoadOverride
                ?? estimator.estimatedLoad(for: scheduledWorkout, athlete: model.athlete).value
            let day = calendar.startOfDay(for: scheduledPlan.date)
            loadByDay[day, default: 0] += load
        }
        var projectedDays: [DayLoad] = []
        var cursor = seriesStart
        while cursor <= displayRange.upperBound {
            projectedDays.append(DayLoad(day: cursor, load: loadByDay[cursor] ?? 0, isProjected: true))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        let projectedMetrics = FitnessMetricsCalculator().metrics(
            for: projectedDays, parameters: model.parameters, seed: seed
        )

        // The runs the longest-run rule compares each run with (MVP5-140): those done in its look-back before the projection
        // starts, and the planned ones not yet done, this one included. Done runs are read from the store once (the model
        // only holds the week view's window); until then the rule sees only the planned ones.
        let lookBack = PlanGuardrails().longestRunLookBackDays
        let since = calendar.date(byAdding: .day, value: -lookBack, to: seriesStart) ?? seriesStart
        loadRecentRunsIfNeeded(from: since, before: seriesStart)
        let sessions = PlanRunSessions.runs(
            done: recentRuns?.items ?? [], planned: (otherPlans + [plan]).filter { $0.completedActivityID == nil },
            dayPlans: otherPlans + [plan], workouts: workoutsByID, since: since, before: seriesStart,
            athlete: model.athlete, calendar: calendar
        )
        let evaluation = PlanEvaluator().evaluate(
            projectedMetrics, races: relevantRaces, cycles: model.cycles, sessions: sessions
        )
        let displayedMetrics = projectedMetrics.filter { displayRange.contains($0.day) }
        // Only the workout's own day: another day's breach is not something this one causes.
        let weekdays = PlanEvaluator().weekdayFindings(
            plans: otherPlans + [plan], workouts: Array(workoutsByID.values), athlete: model.athlete, from: startOfDay
        ).filter { $0.day == startOfDay }
        guardrailFindings = evaluation.findings.filter { displayRange.contains($0.day) } + weekdays
        guardrailDiagnostic = Self.diagnosticDescription(seeded: seed != nil, displayedMetrics: displayedMetrics)
    }

    /// One line per day in `displayedMetrics` with its raw CTL/ATL/TSB/ATL-CTL-ratio/
    /// ``FitnessMetrics/isWarmingUp`` values, plus whether the projection found a real day to seed
    /// from at all — rather than an interpretation of them (see ``recomputeGuardrails()``'s own doc
    /// comment for why this view model stopped trying to explain that in English). The ratio is
    /// `atl/ctl` (`n/a` for a zero-CTL day); ``PlanEvaluator`` no longer has a rule on it, so it is
    /// shown purely as a diagnostic.
    private static func diagnosticDescription(seeded: Bool, displayedMetrics: [FitnessMetrics]) -> String {
        guard !displayedMetrics.isEmpty else {
            return "No projected days landed in the display window."
        }
        let dateFormat = Date.FormatStyle.dateTime.month(.abbreviated).day()
        let lines = displayedMetrics.map { entry -> String in
            let ratio = entry.ctl > 0 ? entry.atl / entry.ctl : nil
            let ratioText = ratio.map { String(format: "%.2f", $0) } ?? "n/a"
            return "\(entry.day.formatted(dateFormat)): CTL=\(entry.ctl.rounded()) ATL=\(entry.atl.rounded()) "
                + "TSB=\(entry.tsb.rounded()) ratio=\(ratioText) warmingUp=\(entry.isWarmingUp)"
        }
        let header = seeded ? "Seeded from real history." : "No real prior day found to seed from."
        return ([header] + lines).joined(separator: "\n")
    }

    /// `date`'s own calendar day through `date` + ``guardrailLookaheadDays`` — deliberately
    /// excludes days before `date`: a finding there reflects the athlete's pre-existing history,
    /// not something adding this workout caused.
    private static func displayRange(around date: Date, calendar: Calendar) -> ClosedRange<Date> {
        let startOfDay = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: guardrailLookaheadDays, to: startOfDay) ?? startOfDay
        return startOfDay...end
    }

    /// Waits for the read of the runs done before the projection (MVP5-140), after which the findings are worked out again;
    /// the rest of ``recomputeGuardrails()`` runs synchronously.
    public func waitForGuardrailRecompute() async {
        await recentRunsLoad?.value
    }

    /// Reads the runs done from `since` to before `start` when those read so far don't cover that span, then works the
    /// findings out again. A failed read leaves the longest-run rule with the planned runs alone.
    private func loadRecentRunsIfNeeded(from since: Date, before start: Date) {
        if let recentRuns, recentRuns.range.lowerBound <= since, recentRuns.range.upperBound >= start { return }
        guard recentRunsLoad == nil, since < start else { return }
        let store = model.stores.activityStore
        recentRunsLoad = Task { [weak self] in
            let items = (try? await store.activityListItems(in: since...start.addingTimeInterval(-1))) ?? []
            guard let self else { return }
            self.recentRuns = (since..<start, items)
            self.recentRunsLoad = nil
            self.recomputeGuardrails()
        }
    }

    /// Test seam for ``guardrailSummaries``' grouping logic in isolation, without needing a real
    /// projection to produce a specific set of findings. Internal (not `public`), reachable from
    /// `TrainingAppKitTests` via `@testable import` only.
    func setGuardrailFindingsForTesting(_ findings: [PlanFinding]) {
        guardrailFindings = findings
    }

    private var athleteCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = model.athlete.timeZone
        return calendar
    }

    /// The earliest day the sheet's `DatePicker` may select — today, in the athlete's calendar.
    /// Matches `MicroCycleViewModel.isPast`'s day-boundary semantics so the in-sheet picker can't be
    /// used to route around the same past-date rule the "+" entry point enforces.
    ///
    /// - Parameter today: Injected rather than read from `.now` internally, matching
    ///   `MicroCycleViewModel.isPast(_:asOf:)`'s own convention (and `TrainingModel.recompute(asOf:)`'s,
    ///   further up the stack) — lets a test pin an exact boundary instead of racing `.now`.
    ///
    /// In edit mode the bound also reaches back to the plan's own day when that's already past (a
    /// missed workout being edited), so the picker can still show the plan's current date rather
    /// than clamping it — it can't be moved to a day earlier than the one it's already on.
    public func minimumDate(asOf today: Date = .now) -> Date {
        let todayStart = athleteCalendar.startOfDay(for: today)
        guard let editingPlan else { return todayStart }
        return min(todayStart, athleteCalendar.startOfDay(for: editingPlan.date))
    }

    /// Instantiates the selected template, checks it can go on the Watch, and schedules it there if
    /// its day is within the next 7 days — `true` on success, in which case the sheet dismisses;
    /// `false` leaves ``saveError`` set for the sheet to show.
    ///
    /// A plan further out isn't scheduled here: ``WatchScheduleSync`` puts it on the Watch once its
    /// day comes within the window, and would remove an entry made any earlier.
    ///
    /// Nothing is persisted to `model` until validation *and* schedule have both already succeeded:
    /// an earlier version added the workout to the library before scheduling — if `schedule` then
    /// failed (a real possibility on-device: no Watch paired, permission revoked, iCloud
    /// unavailable), the workout was already permanently in the library with no `PlannedActivity`
    /// referencing it, and retrying minted a second, equally orphaned workout (`instantiate` assigns
    /// a fresh id every call).
    ///
    /// Not fully airtight the other way, deliberately: if `schedule` succeeds and then
    /// `model.add(workout)`/`model.add(plan)` throws (a local store write failing, e.g. a
    /// transient CloudKit error), WorkoutKit now has an entry for a plan TrainingApp's own store
    /// doesn't have. That entry no longer outlives the session, though: the entry carries the plan's
    /// id, so the next ``WatchScheduleSync`` run finds no such plan and removes it (MVP2-55).
    ///
    /// - Parameter now: The current time, injected so tests can pin the 7-day window.
    @discardableResult
    public func save(asOf now: Date = .now) async -> Bool {
        // Guards against a double-tap landing before the `Task` wrapping this call has actually
        // started running (and so before `isSaving` below would otherwise have caught it), which
        // would otherwise instantiate and persist two separate workouts for one tap.
        guard !isSaving else { return false }
        if let editingPlan {
            return await saveEdit(of: editingPlan, asOf: now)
        }
        guard let selectedTemplate else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let workout = try instantiate(selectedTemplate, name: nameToSave(for: selectedTemplate))
            let plan = PlannedActivity(workoutID: workout.id, date: date, courseID: courseID, notes: notes, testSegmentID: testSegmentID)
            if let scheduler {
                try scheduler.validate(workout)
                if WatchSchedulePlanner.isInWindow(plan.date, asOf: now, calendar: athleteCalendar) {
                    try await scheduler.schedule(plan, workout: workout, athlete: model.athlete, calendar: athleteCalendar)
                }
            }
            try await model.add(workout)
            try await model.add(plan)
            savedPlanID = plan.id
            onPlansChanged?()
            return true
        } catch {
            saveError = "Couldn't save this workout: \(error.localizedDescription)"
            return false
        }
    }

    /// Saves `original` over itself with the edited ``date``/``loadOverride`` and, if any parameter
    /// changed, a new workout (MVP2-39, MVP2-41).
    ///
    /// A parameter change instantiates a *new* workout from ``editedTemplate`` and repoints this plan
    /// at it, rather than rewriting the old one — other plans may share the old workout, and the
    /// change is meant for this plan only. The old workout is then removed from the library if no
    /// plan anywhere still references it.
    ///
    /// If the day moved or the workout was replaced, and the plan's new day is within the next 7
    /// days, the plan is scheduled on WorkoutKit *first*, and only then persisted — the same "don't
    /// persist until WorkoutKit succeeded" ordering ``save(asOf:)`` documents, so a failed schedule
    /// leaves the plan untouched instead of saved somewhere the Watch doesn't know about. Scheduling
    /// replaces the plan's old entry, since entries carry the plan's id (MVP2-55). A plan moved
    /// beyond the window has its old entry removed instead, after saving. That removal and the
    /// unreferenced old workout's are best-effort: by then the edit is saved and correct locally,
    /// and ``WatchScheduleSync`` removes a leftover entry on its next run.
    private func saveEdit(of original: PlannedActivity, asOf now: Date) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        let calendar = athleteCalendar
        var updated = original
        updated.date = date
        updated.expectedLoadOverride = loadOverride
        updated.courseID = courseID
        updated.testSegmentID = testSegmentID
        updated.notes = PlannedActivity.normalizedNotes(notes)
        let dayMoved = !calendar.isDate(original.date, inSameDayAs: date)
        let oldWorkout = editedWorkout
        // What is being saved, read before the first `await`: the form can change while saving.
        let savedValues = parameterValues
        let savedVenue = venue
        let savedTemplateID = editedTemplate?.id
        let inWindow = WatchSchedulePlanner.isInWindow(updated.date, asOf: now, calendar: calendar)
        do {
            var workout = oldWorkout
            var replacesWorkout = false
            if workoutNeedsReplacing, let replacement = effectiveEditedWorkout(), replacement.id != oldWorkout?.id {
                workout = replacement
                updated.workoutID = replacement.id
                replacesWorkout = true
            }
            let needsScheduling = dayMoved || replacesWorkout
            if needsScheduling, let scheduler, let workout {
                try scheduler.validate(workout)
                if inWindow {
                    try await scheduler.schedule(updated, workout: workout, athlete: model.athlete, calendar: calendar)
                }
            }
            if replacesWorkout, let workout {
                try await model.add(workout)
            }
            try await model.add(updated)
            if needsScheduling, !inWindow, let scheduler {
                await scheduler.unschedule(original)
            }
            if replacesWorkout, let oldWorkout {
                _ = try? await model.deleteWorkoutIfUnreferenced(id: oldWorkout.id)
            }
            // What was saved is what further changes are compared with, for a form that stays open.
            editingPlan = updated
            editedWorkout = workout
            originalParameterValues = savedValues
            originalVenue = savedVenue
            if editedTemplate?.id == savedTemplateID { templateReplaced = false }
            onPlansChanged?()
            return true
        } catch {
            saveError = "Couldn't save this workout: \(error.localizedDescription)"
            return false
        }
    }
}

/// One contiguous run of the same ``PlanRule`` across consecutive days, as grouped by
/// ``PlannedWorkoutSheetViewModel/guardrailSummaries``.
public struct GuardrailSummary: Sendable, Hashable, Identifiable {
    public let rule: PlanRule
    /// What is broken, where the rule's name doesn't say enough.
    public let message: String?
    /// The worst (most severe) severity among the findings in this run.
    public let severity: Severity
    public let firstDay: Date
    public let lastDay: Date
    /// How many consecutive days this run spans — always `>= 1`.
    public let dayCount: Int

    public var id: [AnyHashable] { [AnyHashable(rule), AnyHashable(firstDay), AnyHashable(message)] }
}

extension Severity {
    /// `true` if `self` should be treated as worse than `other` — `.risk` > `.warning` > `.info`.
    /// `TrainingCore` doesn't make `Severity` itself `Comparable` (its declaration order already
    /// happens to match this, but that's an implementation detail this makes explicit instead of
    /// relying on).
    func isMoreSevere(than other: Severity) -> Bool {
        func rank(_ severity: Severity) -> Int {
            switch severity {
            case .risk: 0
            case .warning: 1
            case .info: 2
            }
        }
        return rank(self) < rank(other)
    }
}
