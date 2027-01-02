import Foundation
import TrainingCore

/// Drives the Workout Library (MVP2-21, design doc §2.4): the workout templates the athlete can plan,
/// grouped by sport, each with its default title, its steps at the default parameter values, an
/// estimated load, and how it's used in the plan so far. It's also where the athlete creates,
/// edits, duplicates and deletes their own templates (MVP2-140, the Structured Workout creator).
/// The tab will also host MVP5's plan builder.
///
/// The library shows templates rather than `TrainingModel.workouts`: saving a planned workout
/// instantiates its own ``StructuredWorkout`` (MVP2-15), so the stored workouts are per-plan copies,
/// not a list worth browsing. A template's plans are found through the workouts'
/// ``StructuredWorkout/templateID``.
///
/// The counts come from every plan in the store, read by ``reload()``: `TrainingModel.plans` only
/// holds the week view's loaded window. The tab reloads each time it appears and after a plan is
/// saved from it. The athlete is read live, for the load estimates.
@Observable
@MainActor
public final class WorkoutLibraryViewModel {
    let model: TrainingModel
    private let estimator: @MainActor () -> any PlannedLoadEstimator
    private let scheduler: @MainActor () -> (any PlannedWorkoutScheduling)?
    /// Called after a plan is saved from the tab, so the Watch sync can run again (MVP2-55).
    @ObservationIgnored
    public var onPlansChanged: (@MainActor () -> Void)?

    /// Every plan in the store, as of the last ``reload()``.
    public private(set) var plans: [PlannedActivity] = []
    /// Every workout in the store, as of the last ``reload()``.
    public private(set) var workouts: [StructuredWorkout] = []
    /// Set when ``reload()`` fails; the counts then stay as they were.
    public private(set) var loadError: String?
    /// The reload started after a plan is saved from the tab; tests await it.
    @ObservationIgnored
    private(set) var pendingReload: Task<Void, Never>?
    /// Counts ``reload()`` calls, so a reload that finishes after a later one started (the tab's
    /// `.task` and ``pendingReload`` can overlap) drops its older snapshot.
    @ObservationIgnored private var reloadGeneration = 0

    /// The built-in templates the library offers, which can be duplicated but not changed.
    public let builtInTemplates: [WorkoutTemplate]
    /// The templates the library offers: the built-in ones, then the athlete's own by name, as in the
    /// planned-workout sheet's picker (``TrainingModel/libraryTemplates``).
    public var templates: [WorkoutTemplate] {
        builtInTemplates + model.activeTemplates
    }
    /// Set when deleting a template fails; the library shows it as a blocking alert.
    public var actionError: String?
    /// Why the default course couldn't be set or added, for the Default Course row's alert.
    public var defaultCourseError: String?
    /// The folders of the built-in templates, which can't carry their own (MVP2-162).
    @ObservationIgnored let builtInFolders: TemplateFolders
    /// Goes up when a built-in template's folder changes, so the entries are worked out again.
    var foldersVersion = 0
    /// How distances are written in default titles; defaults to the device's measurement system.
    public var distanceSystem: DistanceSystem = Locale.current.measurementSystem == .metric ? .metric : .imperial

    /// One template in the library, with what its row and detail screen show.
    public struct Entry: Identifiable, Equatable, Sendable {
        /// The template itself.
        public let template: WorkoutTemplate
        /// Whether the athlete made this template, so can edit and delete it; `false` for a built-in one.
        public let isCustom: Bool
        /// The template's generated title at its default values (MVP2-110), e.g. "40min Easy Run".
        public let defaultTitle: String
        /// One line per block at the default values, e.g. `"4 × Work 8:00, Recovery 2:00"`; empty
        /// when the template can't be instantiated.
        public let stepLines: [String]
        /// The steps at the default values, as the detail screen's step cards show them (MVP2-143);
        /// empty when the template can't be instantiated.
        public let blockCards: [WorkoutBlockCard]
        /// The estimated load in TRIMP at the default values; `nil` when it can't be estimated.
        /// Always an estimate (MVP2-8).
        public let expectedLoad: Double?
        /// How many plans use a workout made from this template, done and missed ones included.
        public let planCount: Int
        /// The day of the earliest plan from this template that's due today or later and not yet
        /// done; `nil` when there's none.
        public let nextPlannedDate: Date?
        /// The athlete's folder for it inside its kind (MVP2-162): the template's own for a custom one, the app's for a built-in
        /// one (``TemplateFolders``); `nil` for none.
        public var folder: String? = nil

        public var id: UUID { template.id }
        /// The kind of workout it makes, the level between sport and folder (MVP2-162).
        public var kind: WorkoutKind { template.kind }
    }

    /// The entries for one sport, in the order the templates are listed, and the same by kind and folder (MVP2-162).
    public struct SportSection: Identifiable, Equatable, Sendable {
        /// The sport every entry in this section is for.
        public let sport: Sport
        /// The section's templates.
        public let entries: [Entry]
        /// The section's templates by kind, in ``WorkoutKind``'s order; kinds without templates are left out.
        public var kinds: [KindSection] { KindSection.kinds(of: entries, sport: sport) }

        public var id: Sport { sport }
    }

    /// Creates a library view model.
    ///
    /// - Parameters:
    ///   - model: The training model whose plans and athlete the entries are worked out from, and
    ///     that a plan made from the tab is saved into.
    ///   - templates: The built-in templates to list, followed by the athlete's own; defaults to the
    ///     built-in library.
    ///   - estimator: Asked for the estimator each time the entries are worked out, so a refinement from
    ///     completed plans that lands after the tab was created still reaches it (`MicroCycleViewModel`
    ///     returns its own, which also reads `plannedLoadGeneration` so the tab updates). Defaults to
    ///     the plain ``TRIMPPlanEstimator`` the planned-workout sheet defaults to, so the two agree.
    ///   - scheduler: Asked for the planned-workout sheet's scheduler each time one opens (see
    ///     ``makePlanner(for:date:)``), so it follows the Watch setting: `MicroCycleViewModel` returns
    ///     `nil` while sending to the Watch is turned off (MVP2-118). Tests return `nil`.
    ///   - builtInFolders: Where the folders of the built-in templates are kept; defaults to the app's.
    public init(
        model: TrainingModel,
        templates: [WorkoutTemplate] = BuiltInWorkoutTemplates.all,
        estimator: @escaping @MainActor () -> any PlannedLoadEstimator = { TRIMPPlanEstimator() },
        scheduler: @escaping @MainActor () -> (any PlannedWorkoutScheduling)? = { PlannedWorkoutSchedulers.live },
        builtInFolders: TemplateFolders = TemplateFolders()
    ) {
        self.model = model
        self.builtInFolders = builtInFolders
        self.builtInTemplates = templates
        self.estimator = estimator
        self.scheduler = scheduler
    }

    /// Reads every plan and workout from the store, for the plan counts.
    public func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        do {
            let stores = model.stores
            let plans = try await stores.planStore.plans(in: Date.distantPast...Date.distantFuture)
            let workouts = try await stores.workoutStore.workouts()
            guard generation == reloadGeneration else { return }
            self.plans = plans
            self.workouts = workouts
            loadError = nil
        } catch {
            guard generation == reloadGeneration else { return }
            loadError = "Couldn't load your plans: \(error.localizedDescription)"
        }
    }

    /// The library's templates grouped by sport, sections in the order each sport first appears in
    /// ``templates``.
    ///
    /// - Parameter today: Decides which plans count as upcoming for ``Entry/nextPlannedDate``.
    public func sections(asOf today: Date = .now) -> [SportSection] {
        Self.sections(of: entries(asOf: today))
    }

    /// `entries` grouped by sport, sections in the order each sport first appears.
    static func sections(of entries: [Entry]) -> [SportSection] {
        var sports: [Sport] = []
        for entry in entries where !sports.contains(entry.template.sport) {
            sports.append(entry.template.sport)
        }
        return sports.map { sport in
            SportSection(sport: sport, entries: entries.filter { $0.template.sport == sport })
        }
    }

    /// The entries matching `query`, in ``templates``' order, for the search results (MVP2-21). A
    /// template matches when its name, its default title or its sport's name contains every word
    /// of `query`, ignoring case and diacritics; an empty query matches all.
    ///
    /// - Parameters:
    ///   - query: What the athlete typed.
    ///   - today: Decides which plans count as upcoming for ``Entry/nextPlannedDate``.
    public func entries(matching query: String, asOf today: Date = .now) -> [Entry] {
        let search = SearchQuery(query)
        let entries = self.entries(asOf: today)
        guard !search.isEmpty else { return entries }
        return entries.filter { search.matches([$0.template.name, $0.defaultTitle, $0.template.sport.displayName]) }
    }

    /// Every template's entry, in ``templates``' order.
    ///
    /// - Parameter today: Decides which plans count as upcoming for ``Entry/nextPlannedDate``.
    public func entries(asOf today: Date = .now) -> [Entry] {
        entries(of: templates, asOf: today)
    }

    /// The entry of the template with `templateID` alone, without working out the others; `nil` when the
    /// library doesn't offer it.
    ///
    /// - Parameter today: As for ``entries(asOf:)``.
    func entry(templateID: UUID, asOf today: Date = .now) -> Entry? {
        entries(of: templates.filter { $0.id == templateID }, asOf: today).first
    }

    private func entries(of templates: [WorkoutTemplate], asOf today: Date) -> [Entry] {
        let athlete = model.athlete
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = athlete.timeZone
        let startOfToday = calendar.startOfDay(for: today)

        let templateByWorkout = Dictionary(
            workouts.compactMap { workout in workout.templateID.map { (workout.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        var plansByTemplate: [UUID: [PlannedActivity]] = [:]
        for plan in plans {
            guard let templateID = templateByWorkout[plan.workoutID] else { continue }
            plansByTemplate[templateID, default: []].append(plan)
        }

        let customIDs = Set(model.activeTemplates.map(\.id))
        _ = foldersVersion
        return templates.map { template in
            let plans = plansByTemplate[template.id] ?? []
            let workout = try? template.instantiate()
            let load = try? template.expectedLoad(estimator: estimator(), athlete: athlete)
            return Entry(
                template: template,
                isCustom: customIDs.contains(template.id),
                defaultTitle: template.defaultTitle(distanceSystem: distanceSystem),
                stepLines: (workout?.blocks ?? []).map { PlannedWorkoutDetailViewModel.line(for: $0) },
                blockCards: WorkoutBlockCard.cards(for: template, distanceSystem: distanceSystem),
                expectedLoad: load?.value,
                planCount: plans.count,
                nextPlannedDate: plans
                    .filter { $0.completedActivityID == nil && $0.date >= startOfToday }
                    .map(\.date)
                    .min(),
                folder: customIDs.contains(template.id) ? template.folder : builtInFolders.folder(forTemplate: template.id)
            )
        }
    }

    /// The athlete's timezone — the tab formats ``Entry/nextPlannedDate`` with this.
    public var timeZone: TimeZone { model.athlete.timeZone }

    /// The editor for a new template.
    public func makeEditorForNewTemplate() -> WorkoutTemplateEditorViewModel {
        makeEditor(draft: .starter(), isNew: true)
    }

    /// The editor for `template`: for one of the athlete's own, one that replaces it when saved;
    /// for a built-in one, which can't be changed, a copy that's added as a new template.
    public func makeEditor(for template: WorkoutTemplate) -> WorkoutTemplateEditorViewModel {
        let isCustom = model.activeTemplates.contains { $0.id == template.id }
        return makeEditor(draft: WorkoutTemplateDraft(template, duplicating: !isCustom), isNew: !isCustom)
    }

    /// The editor for a copy of `template`, added as a new template when saved.
    public func makeEditorDuplicating(_ template: WorkoutTemplate) -> WorkoutTemplateEditorViewModel {
        makeEditor(draft: WorkoutTemplateDraft(template, duplicating: true), isNew: true)
    }

    private func makeEditor(draft: WorkoutTemplateDraft, isNew: Bool) -> WorkoutTemplateEditorViewModel {
        let editor = WorkoutTemplateEditorViewModel(model: model, draft: draft, isNew: isNew)
        editor.distanceSystem = distanceSystem
        return editor
    }

    /// Deletes one of the athlete's own templates (MVP2-142). One that plans still use is archived
    /// instead (``TemplateRemoval/archived``): it leaves the library, the picker and search, but those
    /// plans keep it for editing their parameters and for exports. A built-in template can't be
    /// deleted: nothing happens.
    ///
    /// - Parameter id: The template's id.
    /// - Returns: What happened, or `nil` when nothing was deleted (a built-in or unknown id, or a
    ///   failure, which sets ``actionError``).
    @discardableResult
    public func deleteTemplate(id: UUID) async -> TemplateRemoval? {
        guard model.activeTemplates.contains(where: { $0.id == id }) else { return nil }
        do {
            return try await model.deleteTemplate(id: id)
        } catch {
            actionError = "Couldn't delete this workout template: \(error.localizedDescription)"
            return nil
        }
    }

    /// The courses to choose a default from.
    public var courses: [CourseSummary] { model.courses }

    /// The template's default course (TRN-56), which may not be on this device yet.
    public func defaultCourseID(ofTemplate id: UUID) -> UUID? {
        model.templateCourseDefaults[id]
    }

    /// Sets the template's default course, or takes it off with `nil`; a failure sets ``defaultCourseError``.
    public func setDefaultCourse(_ courseID: UUID?, forTemplate id: UUID, asOf now: Date = .now) async {
        guard courseID != defaultCourseID(ofTemplate: id) else { return }
        do {
            try await model.setDefaultCourse(courseID, forTemplate: id, asOf: now)
            onPlansChanged?()
        } catch CourseStoreError.testSegmentNotOnCourse {
            defaultCourseError = TestSegmentText.courseRefused
        } catch {
            defaultCourseError = "Couldn't set the default course: \(error.localizedDescription)"
        }
    }

    /// Whether the template has the Test Segment rows (TRN-67): a performance test, or one that already has a segment.
    public func showsTestSegment(ofTemplate id: UUID) -> Bool {
        model.templateTestSegments[id] != nil || model.knownTemplates.first { $0.id == id }?.kind == .test
    }

    /// The template's default test segment, which may not be on this device yet.
    public func defaultTestSegmentID(ofTemplate id: UUID) -> UUID? {
        model.templateTestSegments[id]
    }

    /// Sets the template's default test segment, or takes it off with `nil`; a failure sets ``defaultCourseError``.
    public func setDefaultTestSegment(_ segmentID: UUID?, forTemplate id: UUID, asOf now: Date = .now) async {
        guard segmentID != defaultTestSegmentID(ofTemplate: id) else { return }
        do {
            try await model.setDefaultTestSegment(segmentID, forTemplate: id, asOf: now)
            onPlansChanged?()
        } catch {
            defaultCourseError = "Couldn't set the test segment: \(error.localizedDescription)"
        }
    }

    /// The model the Test Segment rows read courses from.
    var trainingModel: TrainingModel { model }

    /// Whether a GPX file is being read for ``importDefaultCourse(from:forTemplate:asOf:)``.
    public private(set) var isImportingCourse = false

    /// Adds the course of the GPX file at `url` to the Courses list and makes it the template's default;
    /// ``defaultCourseError`` says why not.
    public func importDefaultCourse(from url: URL, forTemplate id: UUID, asOf now: Date = .now) async {
        guard !isImportingCourse else { return }
        isImportingCourse = true
        defer { isImportingCourse = false }
        do {
            let course = try await CoursesViewModel.importCourse(from: url, into: model, asOf: now)
            await setDefaultCourse(course.id, forTemplate: id, asOf: now)
        } catch {
            defaultCourseError = CoursesViewModel.importErrorText(error)
        }
    }

    /// The "Create Planned Workout" sheet's view model with `template` already picked, for the
    /// detail screen's "Plan This Workout" button. Saving runs ``onPlansChanged`` and reloads the
    /// counts.
    ///
    /// - Parameters:
    ///   - template: The template to plan.
    ///   - date: The day the sheet starts on; defaults to today, still editable inside it.
    public func makePlanner(for template: WorkoutTemplate, date: Date = .now) -> PlannedWorkoutSheetViewModel {
        let planner = PlannedWorkoutSheetViewModel(
            model: model, date: date, templates: templates, estimator: estimator(), scheduler: scheduler()
        )
        planner.distanceSystem = distanceSystem
        planner.selectedTemplate = template
        planner.onPlansChanged = { [weak self] in
            guard let self else { return }
            self.onPlansChanged?()
            self.pendingReload = Task { await self.reload() }
        }
        return planner
    }
}
