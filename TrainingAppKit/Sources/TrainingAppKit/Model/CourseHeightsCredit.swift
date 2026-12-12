import Elevation
import Foundation

/// The credit the Copernicus DEM's licence asks for wherever its heights are shown (IOS-163).
enum CourseHeightsCredit {
    /// GeoMapKit's wording of it.
    static let text = CopernicusDEM.attribution
    /// Where the model and its licence are described.
    static let licence = URL(string: "https://registry.opendata.aws/copernicus-dem/")!
}
