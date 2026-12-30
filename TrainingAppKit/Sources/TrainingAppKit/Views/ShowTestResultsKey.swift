import SwiftUI

extension EnvironmentValues {
    /// Shows every test's results (TRN-58), for the Test Result section's "All Results"; `nil` where that isn't offered.
    @Entry var showTestResults: (() -> Void)?
}
