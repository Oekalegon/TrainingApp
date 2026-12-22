// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TrainingAppKit",
    // The iPhone app and the Mac planning app (MAC-100); macOS also lets `swift build`/`swift test` run on
    // the CI runner and locally without an iOS destination.
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "TrainingAppKit", targets: ["TrainingAppKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/Oekalegon/TrainingKit.git", branch: "develop"),
        .package(path: "../TrainingWatchKit"),
        // The map (MVP4-101): own vector renderer, GPX and routes. Public; a branch like TrainingKit, so a fix in the kit
        // reaches the app at the next resolve.
        .package(url: "https://github.com/Oekalegon/GeoMapKit.git", branch: "develop")
    ],
    targets: [
        .target(
            name: "TrainingAppKit",
            dependencies: [
                .product(name: "TrainingCore", package: "TrainingKit"),
                .product(name: "TrainingHealthKit", package: "TrainingKit"),
                .product(name: "TrainingPersistence", package: "TrainingKit"),
                .product(name: "TrainingWorkoutKit", package: "TrainingKit"),
                // The Mac serves the training data to Claude from inside the app (KIT-14).
                .product(name: "TrainingTools", package: "TrainingKit", condition: .when(platforms: [.macOS])),
                .product(name: "TrainingToolsMCP", package: "TrainingKit", condition: .when(platforms: [.macOS])),
                .product(name: "TrainingWatchKit", package: "TrainingWatchKit"),
                .product(name: "GeoCore", package: "GeoMapKit"),
                .product(name: "FeatureStore", package: "GeoMapKit"),
                .product(name: "MapLibrary", package: "GeoMapKit"),
                .product(name: "MapRender", package: "GeoMapKit"),
                .product(name: "MapUI", package: "GeoMapKit"),
                .product(name: "Tracks", package: "GeoMapKit"),
                .product(name: "TrackOverlays", package: "GeoMapKit"),
                // The way along paths between two points of a course being drawn (IOS-162).
                .product(name: "TrackMatching", package: "GeoMapKit"),
                // Heights for courses without them (IOS-163): the Copernicus DEM read on the Mac, a grid per map block.
                .product(name: "Elevation", package: "GeoMapKit"),
                // The Mac builds the map blocks for the places the athlete trains (MVP4-106); the iPhone only reads them.
                .product(name: "MapBuilder", package: "GeoMapKit", condition: .when(platforms: [.macOS])),
                .product(name: "Regions", package: "GeoMapKit", condition: .when(platforms: [.macOS]))
            ],
            // The world overview (MVP4-103), a small map of the whole world under the maps the athlete adds.
            resources: [.copy("Resources/world-overview.gmk")]
        ),
        .testTarget(
            name: "TrainingAppKitTests",
            dependencies: [
                "TrainingAppKit",
                .product(name: "GeoCore", package: "GeoMapKit"),
                .product(name: "FeatureStore", package: "GeoMapKit"),
                .product(name: "Tracks", package: "GeoMapKit")
            ]
        )
    ]
)
