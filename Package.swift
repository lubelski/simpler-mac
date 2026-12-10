// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "simpler-mac",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        // The simplification model, the switches and their storage, and every rule a
        // simplification follows, such as which clicks and keys Block full screen drops. No UI
        // and no system calls, so all of it is tested without a screen.
        .target(name: "SimplerMacCore"),
        // What both apps show of the Apps Menu: its file on disk, each thing's icon, opening a
        // thing, and the panel. Simpler Mac draws the panel in its renders and the icons in
        // Settings; the Apps Menu app shows the panel.
        .target(name: "AppsMenuKit", dependencies: ["SimplerMacCore"]),
        // The app: the menu bar panel, Settings, the updater, and each simplification's system
        // side (event taps and Accessibility calls).
        .executableTarget(
            name: "simpler-mac",
            dependencies: ["SimplerMacCore", "AppsMenuKit", .product(name: "Sparkle", package: "Sparkle")]
        ),
        // The Apps Menu: a small second app inside Simpler Mac's bundle, kept in the Dock, that
        // opens its panel on each click. `scripts/bundle.sh` nests it at
        // Contents/Helpers/Apps Menu.app.
        .executableTarget(name: "apps-menu", dependencies: ["SimplerMacCore", "AppsMenuKit"]),
        .testTarget(name: "SimplerMacCoreTests", dependencies: ["SimplerMacCore"]),
    ]
)
