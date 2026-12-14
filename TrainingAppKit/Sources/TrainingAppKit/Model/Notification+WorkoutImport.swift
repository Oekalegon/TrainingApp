import Foundation

extension Notification.Name {
    /// Posted after workouts that reached Health on their own (MVP2-121) were imported in the
    /// background, so a running UI can refresh the caches an import normally refreshes itself.
    public static let trainingAppDidImportWorkouts = Notification.Name("TrainingAppDidImportWorkouts")
}

extension Notification.Name {
    /// Posted when the background route catch-up (MAC-108) stored routes, so a running UI can offer them to the Mac.
    public static let trainingAppDidFindRoutes = Notification.Name("TrainingAppDidFindRoutes")

    /// Posted when the background series backfill (IOS-127, IOS-128) filled in workouts' elevation, cadence, running
    /// dynamics or power, so a running UI can offer the changed workouts to the Mac.
    public static let trainingAppDidFillSeries = Notification.Name("TrainingAppDidFillSeries")
}
