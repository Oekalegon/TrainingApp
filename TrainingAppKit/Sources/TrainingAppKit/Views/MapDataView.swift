import SwiftUI

/// More ▸ Map Data (IOS-113): whose data the maps are. The activity sheet's map shows the OpenStreetMap credit only for a few
/// seconds, which the guidelines allow while the credit stays findable in the app; this is where. The heights of courses
/// without their own come from the Copernicus DEM (IOS-163), whose credit is here too.
struct MapDataView: View {
    static let openStreetMapCopyright = URL(string: "https://www.openstreetmap.org/copyright")!

    var body: some View {
        List {
            Section {
                Link("OpenStreetMap Copyright and Licence", destination: Self.openStreetMapCopyright)
            } footer: {
                Text("Map data © OpenStreetMap contributors, available under the Open Database Licence. World overview made with Natural Earth.")
            }
            Section {
                Link("Copernicus DEM", destination: CourseHeightsCredit.licence)
            } footer: {
                Text("The heights of courses without their own: \(CourseHeightsCredit.text)")
            }
        }
        .navigationTitle(MoreRoute.mapData.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
