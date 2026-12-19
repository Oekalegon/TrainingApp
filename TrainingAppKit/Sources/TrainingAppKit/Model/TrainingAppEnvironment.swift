import Foundation
import os
import TrainingCore
import TrainingWatchKit
import TrainingHealthKit
import TrainingPersistence
import HealthKit
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

/// Builds and owns the single `TrainingModel` this app runs on, plus the HealthKit-backed
/// ``ActivityRefreshing`` pull-to-refresh calls into.
///
/// Single-athlete only, per this app's MVP 1 scope (design doc §3.1) — there is no roster to
/// choose between, so exactly one `TrainingModel` for the app's lifetime. Views/view models
/// should depend on ``ActivityRefreshing`` (and, where they need it, `TrainingModel` directly)
/// rather than this concrete type, so they stay testable against `InMemoryStore` without
/// HealthKit or CloudKit involved.
@MainActor
public final class TrainingAppEnvironment: ActivityRefreshing {
    public let model: TrainingModel
    /// Keeps the Watch's scheduled workouts in step with the plans (MVP2-55); `nil` where
    /// WorkoutKit isn't available.
    public let watchSync: WatchScheduleSync?
    /// Keeps the Watch app's heart-rate zones in step with the athlete's (WATCH-102); `nil` where
    /// WatchConnectivity isn't available.
    public let watchZoneSync: WatchZoneSync?
    /// The settings for the watch's sound and haptics (WATCH-107).
    public let watchCueSync: WatchCueSync?
    /// The athlete's run screens for the watch (WATCH-109, WATCH-134), sent with the zones and the plan.
    public let watchScreenSync: WatchScreenSetSync?
    /// Pairs with the Mac app and sends it the completed workouts (MAC-102, MAC-103).
    public let macUpload: MacUploadViewModel
    private let importer: any ActivityImporting
    private let healthStore: HKHealthStore
    private let athleteReader: HealthKitAthleteReader
    /// Posts a notification for each workout that arrives in the background (IOS-174).
    public private(set) lazy var workoutNotifier = NewWorkoutNotifier(model: model, poster: UserNotificationPoster())
    /// Imports workouts as soon as Health has them (MVP2-121); see ``startWorkoutObservation()``.
    private lazy var workoutBackgroundImport = WorkoutBackgroundImport(
        observer: HealthKitWorkoutObserver(healthStore: healthStore),
        onNewWorkouts: { [weak self] in await self?.importArrivedWorkouts() }
    )
    /// The one environment the app runs on, shared by the app delegate (which starts workout
    /// observation at launch, also when HealthKit launches the app in the background) and the UI.
    private static var sharedTask: Task<TrainingAppEnvironment, Error>?

    private init(
        model: TrainingModel,
        importer: any ActivityImporting,
        healthStore: HKHealthStore,
        store: SwiftDataStore
    ) {
        self.model = model
        // One channel carries both the zones and the plan to the Watch app (WATCH-102, WATCH-103).
        let watchChannel = WatchSyncChannel.live()
        watchChannel?.activate()
        let planSync = watchChannel.map { WatchPlanSync(model: model, sender: $0) }
        self.watchSync = WatchScheduleSync.live(model: model, planSync: planSync)
        self.watchScreenSync = watchChannel.map { WatchScreenSetSync(sender: $0, planSync: planSync) }
        self.watchZoneSync = watchChannel.map { WatchZoneSync(sender: $0) }
        self.watchCueSync = watchChannel.map { WatchCueSync(sender: $0) }
        self.macUpload = MacUploadViewModel(
            secrets: KeychainLinkSecrets(account: "phone"),
            connector: AdvertisingLinkConnector(),
            sender: LinkSender(
                store: store, profile: { try await store.athleteProfile() }, routes: store, wanted: .app, courses: store),
            maps: .app, heights: .app
        )
        self.importer = importer
        self.healthStore = healthStore
        self.athleteReader = HealthKitAthleteReader(healthStore: healthStore)
    }

    /// Reads what HealthKit recorded for recent workouts (MVP2-146 spike), for the Developer screen.
    public var workoutInspector: any WorkoutInspecting {
        HealthKitWorkoutInspector(healthStore: healthStore)
    }

    /// The app's CloudKit container, as in `iOS/Resources/TrainingApp.entitlements`: what the
    /// introduction and the iCloud banner ask about (MVP2-147).
    public static let cloudKitContainerIdentifier = "iCloud.org.oekalegon.trainingkit.shared"

    /// The environment this app instance runs on, created on first use and shared afterwards.
    ///
    /// Both the app delegate and the launch view ask for it, and two environments would open the
    /// store twice. A failed creation isn't kept, so the next call tries again.
    ///
    /// - Throws: Whatever ``make()`` throws.
    public static func shared() async throws -> TrainingAppEnvironment {
        if let sharedTask {
            return try await sharedTask.value
        }
        let task = Task { try await make() }
        sharedTask = task
        do {
            return try await task.value
        } catch {
            sharedTask = nil
            throw error
        }
    }

    /// Creates the environment this app instance runs on.
    ///
    /// The CloudKit container used is whichever `com.apple.developer.icloud-container-identifiers`
    /// entry the app target's entitlements declare — `TrainingPersistenceContainer` itself has no
    /// opinion on the identifier (see `docs/design/trainingApp-design.md` §3.2).
    ///
    /// The container is built off the main actor: the first launch after the container was split
    /// (MVP2-131) copies the old store's activities, with their heart-rate samples, into the local-only
    /// store, which can take a while and mustn't block the launch screen.
    ///
    /// - Throws: Whatever `TrainingPersistenceContainer.make()` or the store throws.
    public static func make() async throws -> TrainingAppEnvironment {
        let (model, store) = try await openModel()
        let healthStore = HKHealthStore()
        // `store` is passed as `activityStore` so a re-imported workout's existing `id` is looked
        // up and reused rather than duplicated — see `HealthKitActivityImporter`'s own doc comment
        // for the bug this avoids.
        let importer = HealthKitActivityImporter(healthStore: healthStore, activityStore: store, routeStore: store)
        return TrainingAppEnvironment(
            model: model, importer: importer, healthStore: healthStore, store: store
        )
    }

    /// Opens the app's stores and builds the model on them: what this environment and the Mac's
    /// ``PlanningSession`` share.
    ///
    /// - Parameters:
    ///   - cloudKitDatabase: What the synced store uses; `.none` for tests.
    ///   - isStoredInMemoryOnly: `true` for a throwaway model (tests, sample data).
    /// - Throws: Whatever `TrainingPersistenceContainer.make()` or the store throws.
    static func openModel(
        cloudKitDatabase: ModelConfiguration.CloudKitDatabase = .automatic,
        isStoredInMemoryOnly: Bool = false
    ) async throws -> (TrainingModel, SwiftDataStore) {
        let store = try await openStore(cloudKitDatabase: cloudKitDatabase, isStoredInMemoryOnly: isStoredInMemoryOnly)
        return (try await model(on: store), store)
    }

    /// Opens the app's stores. See ``openModel(cloudKitDatabase:isStoredInMemoryOnly:)``.
    static func openStore(
        cloudKitDatabase: ModelConfiguration.CloudKitDatabase = .automatic,
        isStoredInMemoryOnly: Bool = false
    ) async throws -> SwiftDataStore {
        let container = try await Task.detached(priority: .userInitiated) {
            try TrainingPersistenceContainer.make(
                cloudKitDatabase: cloudKitDatabase, isStoredInMemoryOnly: isStoredInMemoryOnly
            )
        }.value
        return SwiftDataStore(modelContainer: container)
    }

    /// A model on `store`.
    ///
    /// - Parameter athlete: The profile to run on instead of the stored one: the Mac's, received from the
    ///   iPhone (MAC-103).
    static func model(on store: SwiftDataStore, athlete: AthleteProfile? = nil) async throws -> TrainingModel {
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store,
            goalStore: store, templateStore: store, trainingPlanStore: store, routeStore: store,
            shoeStore: store, courseStore: store
        )
        let stored = athlete == nil ? try await store.athleteProfile() : athlete
        return TrainingModel(stores: stores, athlete: stored ?? placeholderAthlete())
    }

    /// See ``ActivityRefreshing/refreshActivities(asOf:)``.
    ///
    /// Also refreshes the athlete's biometrics from HealthKit (design doc §2.3's expectation that
    /// this screen shows real imported data) — see ``refreshAthleteProfile(asOf:)``.
    public func refreshActivities(asOf today: Date) async throws {
        try await model.importActivities(from: importer, asOf: today)
        await refreshAthleteProfile(asOf: today)
        catchUpRoutes()
    }

    /// The launch's backfill, kept so it is only started once.
    private var activityBackfill: Task<Void, Never>?

    /// Works out the best efforts of runs stored before IOS-139 and reads the weather and heart-rate sensors of workouts
    /// imported before IOS-137 and IOS-151, in the background and once per launch. Also starts the route catch-up, which
    /// ends with the elevation and cadence series of activities imported before they were read (IOS-127). Call it after
    /// the app has opened, not on a background launch: imports wait behind it. A failure is only logged.
    public func backfillStoredActivities() {
        guard activityBackfill == nil else { return }
        activityBackfill = Task { [model, healthStore] in
            await BestEffortsBackfill.run { try await model.backfillBestEfforts() }
            let reader = HealthKitWeatherReader(healthStore: healthStore)
            await WeatherBackfill.run { try await model.backfillWeather(using: reader) }
            let sensorReader = HealthKitHeartRateSensorReader(healthStore: healthStore)
            await HeartRateSensorBackfill.run { try await model.backfillHeartRateSensors(using: sensorReader) }
        }
        catchUpRoutes()
    }

    /// See ``ActivityRefreshing/resyncActivities(asOf:)``.
    public func resyncActivities(asOf today: Date) async throws {
        try await model.resyncActivities(from: importer, asOf: today)
        await refreshAthleteProfile(asOf: today)
    }

    /// Reads a `HealthKitAthleteSnapshot` and merges it into `model.athlete`, persisting the
    /// result if anything actually changed. Errors are swallowed — `HealthKitAthleteReader`
    /// itself already treats a denied/missing data type as `nil` per field rather than throwing,
    /// so a save failure here shouldn't take down `refreshActivities(asOf:)`, which just
    /// successfully imported real activity data.
    ///
    /// Goes through `TrainingModel.updateAthlete(asOf:_:)` (MVP2-101), so the merge runs on
    /// whatever profile is current when its turn comes in TrainingKit's queue. Merging into a copy
    /// read before the save and assigning it afterwards could drop a max heart rate the athlete
    /// accepted in the meantime (MVP2-56), or be dropped by it.
    private func refreshAthleteProfile(asOf today: Date) async {
        let snapshot = await athleteReader.snapshot(asOf: today)
        try? await model.updateAthlete(asOf: today) { $0.merging(snapshot, asOf: today) }
    }

    /// Starts importing new workouts as soon as Health has them, also while the app is closed
    /// (MVP2-121). Safe to call again: once it's running, later calls do nothing, and a call after a
    /// failed start (HealthKit not authorized yet) tries again.
    ///
    /// Call it on every launch, early — HealthKit wakes the app in the background only for a query
    /// the new process has registered — and again once the athlete grants access.
    public func startWorkoutObservation() async {
        await workoutBackgroundImport.start()
    }

    /// Whether the app is open in front: not in the background, nor launched there by HealthKit.
    private static var isAppActive: Bool {
        #if canImport(UIKit)
        UIApplication.shared.applicationState == .active
        #else
        true
        #endif
    }

    /// What a "new workout" notification does: see ``ArrivedWorkoutImport/run(refresher:watchSync:asOf:notify:)``.
    /// The UI is told through ``Foundation/Notification/Name/trainingAppDidImportWorkouts``.
    func importArrivedWorkouts(asOf today: Date = .now) async {
        await ArrivedWorkoutImport.run(refresher: self, watchSync: watchSync, asOf: today) {
            // A workout that came while the app is closed gets a notification (IOS-174).
            await workoutNotifier.check(asOf: today, isInBackground: !Self.isAppActive)
            NotificationCenter.default.post(name: .trainingAppDidImportWorkouts, object: nil)
        }
    }

    /// See ``ActivityRefreshing/requestAuthorization()``.
    ///
    /// Then starts workout observation (MVP2-121): background delivery can only be enabled once
    /// HealthKit access has been granted, so the launch-time start fails on a first run.
    public func requestAuthorization() async throws {
        try await HealthKitAuthorization.requestAuthorization(for: healthStore)
        await startWorkoutObservation()
    }

    /// See ``ActivityRefreshing/hasUnansweredRouteAccess()``.
    ///
    /// Asks about routes together with workouts: HealthKit throws an Objective-C exception (which ends
    /// the app) for a route request without its parent workout type. Workouts are answered on any
    /// device that imports, so the status is the routes'.
    public func hasUnansweredRouteAccess() async -> Bool {
        let types: Set<HKObjectType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let status = try? await healthStore.statusForAuthorizationRequest(toShare: [], read: types)
        return status == .shouldRequest
    }

    /// See ``ActivityRefreshing/readRoutesAgain()``.
    public func readRoutesAgain() async {
        do {
            try await model.forgetRouteChecks()
        } catch {
            // The catch-up then passes over the workouts found without a route before.
            Self.logger.error("Forgetting route checks failed: \(error.localizedDescription, privacy: .public)")
        }
        catchUpRoutes()
    }

    /// Reads the routes of workouts imported before routes were (MAC-108), in passes of
    /// ``RouteCatchUpSchedule/batch`` so an import never waits long behind one, in the background so a refresh
    /// doesn't wait for it. One run at a time, until ``RouteCatchUpSchedule/continues(after:)`` says stop.
    /// When it stored routes it posts `.trainingAppDidFindRoutes`, so they reach the Mac without waiting
    /// for the next opening. Elevation comes from the stored routes, so the series backfill follows.
    private func catchUpRoutes() {
        guard routeCatchUp == nil else { return }
        let reader = HealthKitRouteReader(healthStore: healthStore)
        routeCatchUp = Task { [model] in
            var found = 0
            defer {
                routeCatchUp = nil
                if found > 0 { NotificationCenter.default.post(name: .trainingAppDidFindRoutes, object: nil) }
                // A task of its own: it can take long, and neither the routes found nor the next catch-up wait for it.
                backfillSeries()
            }
            while !Task.isCancelled {
                let result: RouteCatchUpResult?
                do {
                    result = try await model.catchUpRoutes(using: reader, limit: RouteCatchUpSchedule.batch)
                } catch {
                    Self.logger.error("Route catch-up failed: \(error.localizedDescription, privacy: .public)")
                    result = nil
                }
                found += result?.routesSaved ?? 0
                guard RouteCatchUpSchedule.continues(after: result) else { break }
            }
        }
    }

    /// Fills in the elevation, cadence, running dynamics and power series (see ``SeriesBackfill``). One run at a time.
    /// When it changed workouts it posts `.trainingAppDidFillSeries`, so they reach the Mac without waiting for the next
    /// opening: a workout of the last 90 days whose series changed is sent again.
    private func backfillSeries() {
        guard seriesBackfill == nil else { return }
        let reader = HealthKitSeriesReader(healthStore: healthStore)
        seriesBackfill = Task { [model] in
            defer { seriesBackfill = nil }
            let updated = await SeriesBackfill.run(reader: reader) { reader, limit in
                try await model.backfillSeries(using: reader, limit: limit)
            }
            if updated > 0 { NotificationCenter.default.post(name: .trainingAppDidFillSeries, object: nil) }
        }
    }

    /// See ``ActivityRefreshing/hasUnansweredSeriesAccess()``. Together with workouts, as the series reader checks.
    /// The running dynamics (IOS-129) and power (IOS-128) types count too, so an install that answered about cadence
    /// before they were read is asked again. So does body mass (IOS-188), for watts per kilogram.
    public func hasUnansweredSeriesAccess() async -> Bool {
        let types: Set<HKObjectType> = [
            HKObjectType.workoutType(), HKQuantityType(.stepCount), HKQuantityType(.cyclingCadence),
            HKQuantityType(.runningVerticalOscillation), HKQuantityType(.runningGroundContactTime),
            HKQuantityType(.runningStrideLength), HKQuantityType(.runningPower), HKQuantityType(.cyclingPower),
            HKQuantityType(.bodyMass),
        ]
        let status = try? await healthStore.statusForAuthorizationRequest(toShare: [], read: types)
        return status == .shouldRequest
    }

    /// See ``ActivityRefreshing/readSeriesAgain()``.
    public func readSeriesAgain() async {
        // A running pass may have started before access was granted: let it end first.
        await seriesBackfill?.value
        backfillSeries()
    }

    private static let logger = Logger(subsystem: "TrainingApp", category: "Routes")
    private var routeCatchUp: Task<Void, Never>?
    private var seriesBackfill: Task<Void, Never>?

    /// See ``ActivityRefreshing/hasUnansweredDistanceAccess()``: whether HealthKit would show its sheet
    /// for the distance and speed types, and only those, so the "Allow distance" banner never appears
    /// for some other type it doesn't explain.
    public func hasUnansweredDistanceAccess() async -> Bool {
        let metersPerSecond = HKUnit.meter().unitDivided(by: .second())
        let distanceTypes: Set<HKObjectType> = HealthKitAuthorization.readTypes.filter {
            guard let type = $0 as? HKQuantityType else { return false }
            return type.is(compatibleWith: .meter()) || type.is(compatibleWith: metersPerSecond)
        }
        let status = try? await healthStore.statusForAuthorizationRequest(toShare: [], read: distanceTypes)
        return status == .shouldRequest
    }

    /// A blank athlete profile used until the first HealthKit import populates real biometrics.
    nonisolated static func placeholderAthlete() -> AthleteProfile {
        AthleteProfile(
            sex: .unspecified,
            paceModel: PaceModel(thresholdPaceSecondsPerKilometer: 300),
            timeZone: .current,
            heartRateZoneHistory: []
        )
    }
}
