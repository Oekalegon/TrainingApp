import SwiftUI

extension View {
    /// Shows this sheet on pure black with dark grey cards and rows, like the app's other screens (IOS-117,
    /// `docs/design/activity-sheet.md`, Presentation).
    ///
    /// The iPhone app is dark only (IOS-100). At the base interface level the dark grouped background is pure black
    /// and rows and cards (``CardStyle/surface``) are dark grey. A sheet is raised to the elevated level, which turns
    /// its background dark grey and its rows a lighter grey. This puts the sheet, and every screen pushed inside it,
    /// back at the base level, so the system colours give black and dark grey there too, without each view setting
    /// its own, and makes the sheet's own backdrop black. Apply it to the content of every `.sheet` and
    /// `.fullScreenCover` on the iPhone, outside its `NavigationStack`. On the Mac it does nothing, so the Mac keeps
    /// its own look.
    func baseInterfaceLevel() -> some View {
        #if os(iOS)
        background(BaseInterfaceLevelInstaller())
            // The sheet's own backdrop, behind content that doesn't fill it (a picker above a `Form`), is drawn by
            // the presentation, outside the overridden controller, so it is set here.
            .presentationBackground(.black)
        #else
        self
        #endif
    }
}

#if os(iOS)
/// An empty child controller that sets the base level on the outermost controller it sits in: for a sheet, the
/// presented controller, so the override covers the sheet's background, navigation bar and pushed screens.
private struct BaseInterfaceLevelInstaller: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func loadView() {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            self.view = view
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            guard var outermost = parent else { return }
            while let next = outermost.parent { outermost = next }
            outermost.traitOverrides.userInterfaceLevel = .base
        }
    }
}
#endif
