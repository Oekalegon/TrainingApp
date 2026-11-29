// The map library is part of what the app target needs from this package (it builds one and passes it to `AppTabView`), so it is
// re-exported: the app imports `TrainingAppKit` and no kit module of its own. That makes `MapLibrary` part of this package's public
// surface, so a change to its API is a change to this one.
@_exported import MapLibrary
