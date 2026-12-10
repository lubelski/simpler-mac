import SimplerMacCore

/// Every simplification the app has, in the order the menu and Settings list them.
///
/// To add a simplification, write a type that conforms to `Simplification` in a file of its
/// own and add one line here.
enum SimplificationRegistry {
    @MainActor static let all: [any Simplification.Type] = [
        AppsMenuSimplification.self,
        BlockFullscreenSimplification.self,
        DesktopClickKeepsWindowsSimplification.self,
        KeepStageManagerOffSimplification.self,
        KeepDockAsItIsSimplification.self,
        TurnOffScreenCornersSimplification.self,
        HideAskSiriSimplification.self,
    ]

    /// The live simplifications, which act on the Mac once started.
    @MainActor
    static func makeAll(context: SimplificationContext) -> [any Simplification] {
        all.map { $0.init(context: context) }
    }
}
