import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI

/// `--render-previews <folder>`: draws the menu panel and each Settings page offscreen
/// with stand-in simplifications, writes PNG files, and exits. It never shows a window, never
/// takes focus, never starts a simplification, and never reads or writes the real preferences.
@MainActor
enum PreviewRenderer {
    static let argument = "--render-previews"

    /// A stand-in for a real simplification: the same name and sentences, and a start and stop
    /// that do nothing.
    private final class PreviewSimplification: Simplification {
        nonisolated(unsafe) static var current: SimplificationInfo?
        static var info: SimplificationInfo { current! }
        private let shown: SimplificationInfo
        var info: SimplificationInfo { shown }
        required init(context: SimplificationContext) { shown = Self.current! }
        func start() {}
        func stop() {}
    }

    private final class StandInPermission: AccessibilityPermission {
        var trusted: Bool
        init(trusted: Bool) { self.trusted = trusted }
        func isTrusted() -> Bool { trusted }
        func request() {}
    }

    static func render(to folder: URL) {
        let app = NSApplication.shared
        // No Dock icon, no menu bar, and no activation.
        app.setActivationPolicy(.prohibited)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            print("Could not create \(folder.path): \(error.localizedDescription)")
            exit(1)
        }

        let suite = "dev.lubelski.simpler-mac.preview"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        func model(
            trusted: Bool, off: Set<String> = [], on: Set<String> = [], asked: Bool = false, activity: [String] = [],
            appsMenu: AppsMenuContents = AppsMenuSamples.page
        ) -> AppModel {
            defaults.removePersistentDomain(forName: suite)
            let simplifications: [any Simplification] = SimplificationRegistry.all.map { type in
                PreviewSimplification.current = type.info
                return PreviewSimplification(context: .silent)
            }
            let controller = SimplificationController(
                simplifications: simplifications, permission: StandInPermission(trusted: trusted), defaults: defaults)
            for id in off { controller.setEnabled(id, false) }
            for id in on { controller.setEnabled(id, true) }
            if asked { controller.requestPermission() }
            let log = ActivityLog()
            let start = Calendar.current.date(bySettingHour: 10, minute: 4, second: 0, of: Date())!
            for (offset, text) in activity.enumerated() {
                log.record(text, at: start.addingTimeInterval(Double(offset) * 95))
            }
            return AppModel(
                simplifications: controller, log: log, updater: .unavailable(),
                appsMenu: AppsMenuLibrary(previewContents: appsMenu))
        }

        var written: [URL] = []
        func save(_ name: String, _ image: NSBitmapImageRep?) {
            guard let image, let data = image.representation(using: .png, properties: [:]) else {
                print("Could not render \(name)")
                return
            }
            let url = folder.appending(path: "\(name).png")
            do {
                try data.write(to: url)
                written.append(url)
            } catch {
                print("Could not write \(url.path): \(error.localizedDescription)")
            }
        }

        let looks: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        let fullscreen = BlockFullscreenSimplification.info.id
        // A mix of switches: the Apps Menu and two of the settings on, two off.
        let mixed: Set<String> = [
            AppsMenu.id, DesktopClickKeepsWindowsSimplification.info.id, TurnOffScreenCornersSimplification.info.id,
        ]

        // The menu panel's one line in each of its forms: before access is allowed (one
        // waiting), working (one on), nothing on, several on, all on, and a mix of some on and
        // one waiting before access is allowed, where the settings work without it.
        let all = Set(SimplificationRegistry.all.map { $0.info.id })
        let panels: [(String, AppModel)] = [
            ("panel-needs-permission", model(trusted: false)),
            ("panel-working", model(trusted: true)),
            ("panel-none-on", model(trusted: true, off: [fullscreen])),
            ("panel-several-on", model(trusted: true, on: mixed)),
            ("panel-all-on", model(trusted: true, on: all)),
            ("panel-mixed-needs-permission", model(trusted: false, on: mixed)),
        ]
        for (name, panelModel) in panels {
            for (look, appearance) in looks {
                save("\(name)-\(look)", window(MenuPanel(model: panelModel).fixedSize(), size: nil, defaults: defaults, appearance: appearance))
            }
        }

        let placeholderBuild = BuildInfo(
            version: "0.1", build: "12", commit: "0a1b2c3", signing: "Signed with a certificate from team TEAM000000")

        // Settings, each page, at the size the window opens at. System Access before and
        // after access is allowed, light and dark. Each simplification's page in both looks,
        // with a mix of switches so the sidebar's second lines show some on and some off.
        let sample = [
            "Zoomed a window in Safari in place of full screen.",
            "Blocked the full screen shortcut in Notes.",
            "Brought Preview back out of full screen.",
        ]
        let mixedModel = model(trusted: true, on: mixed)
        var settings: [(String, SettingsSection, AppModel, [(String, NSAppearance.Name)])] = [
            ("settings-general", .general, model(trusted: true), looks),
            ("settings-system-access-needs-permission", .systemAccess, model(trusted: false), looks),
            ("settings-system-access-after-button-pressed", .systemAccess, model(trusted: false, asked: true), looks),
            ("settings-system-access-allowed", .systemAccess, model(trusted: true), looks),
        ]
        for info in mixedModel.simplifications.infos {
            settings.append(("settings-simplification-\(info.id)", .simplification(info.id), mixedModel, looks))
        }
        settings += [
            ("settings-simplification-\(fullscreen)-needs-permission", .simplification(fullscreen),
             model(trusted: false, on: mixed), looks),
            ("settings-debugging-mixed", .debugging, model(trusted: false, on: mixed), [("light", .aqua)]),
            // The Apps Menu's page opened as a list, as the panel is set to, and with nothing in
            // the menu. Its grid, light and dark, is settings-simplification-apps-menu above.
            ("settings-simplification-\(AppsMenu.id)-list", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageAsList), [("light", .aqua)]),
            ("settings-simplification-\(AppsMenu.id)-sections", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithSections), [("light", .aqua)]),
            ("settings-simplification-\(AppsMenu.id)-sections-list", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithSectionsAsList), [("light", .aqua)]),
            ("settings-simplification-\(AppsMenu.id)-empty", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: .empty), [("light", .aqua)]),
            // Many things, so the things area fills the window's free height and scrolls, a
            // section with nothing in it yet, long names on two lines, and Unfiled last.
            ("settings-simplification-\(AppsMenu.id)-unfiled", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.withUnfiled), [("light", .aqua)]),
            ("settings-simplification-\(AppsMenu.id)-unfiled-list", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.withUnfiledAsList), [("light", .aqua)]),
            // Apps that open a new window or a new tab each time, as the list says it.
            ("settings-simplification-\(AppsMenu.id)-new-window-list", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.newWindowsAsList), looks),
            ("settings-simplification-\(AppsMenu.id)-many", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithMany), looks),
            ("settings-simplification-\(AppsMenu.id)-many-list", .simplification(AppsMenu.id),
             model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithManyAsList), [("light", .aqua)]),
            ("settings-debugging", .debugging, model(trusted: true, activity: sample), looks),
        ]
        func saveSettings(_ name: String, _ section: SettingsSection, _ settingsModel: AppModel,
                          _ styles: [(String, NSAppearance.Name)], size: CGSize) {
            for (look, appearance) in styles {
                defaults.set(section.rawValue, forKey: SettingsRootView.selectedSectionKey)
                save("\(name)-\(look)", window(
                    SettingsRootView(model: settingsModel, previewBuild: placeholderBuild),
                    size: size, defaults: defaults, appearance: appearance))
            }
        }
        for (name, section, settingsModel, styles) in settings {
            saveSettings(name, section, settingsModel, styles, size: SettingsRootView.size)
        }

        // The window at its smallest and at a large size, light and dark: the pages with
        // pictures, and the fixed pages at the smallest size.
        let large = CGSize(width: 1200, height: 860)
        let corners = TurnOffScreenCornersSimplification.info.id
        for id in [AppsMenu.id, fullscreen, corners] {
            saveSettings("settings-window-minimum-\(id)", .simplification(id), mixedModel, looks,
                         size: SettingsRootView.minimumSize)
            saveSettings("settings-window-large-\(id)", .simplification(id), mixedModel, looks, size: large)
        }
        // The Apps Menu's things in a large window take its free height.
        saveSettings("settings-window-large-\(AppsMenu.id)-many", .simplification(AppsMenu.id),
                     model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithMany), [("light", .aqua)],
                     size: large)
        saveSettings("settings-window-minimum-\(AppsMenu.id)-many", .simplification(AppsMenu.id),
                     model(trusted: true, on: mixed, appsMenu: AppsMenuSamples.pageWithMany), [("light", .aqua)],
                     size: SettingsRootView.minimumSize)
        for (name, section) in [("general", SettingsSection.general), ("system-access", .systemAccess), ("debugging", .debugging)] {
            saveSettings("settings-window-minimum-\(name)", section, model(trusted: true, activity: sample),
                         [("light", .aqua)], size: SettingsRootView.minimumSize)
        }
        for (name, trusted, asked) in [("needs-permission", false, false), ("after-button-pressed", false, true)] {
            saveSettings("settings-window-minimum-system-access-\(name)", .systemAccess,
                         model(trusted: trusted, asked: asked), looks, size: SettingsRootView.minimumSize)
        }
        saveSettings("settings-window-minimum-\(DesktopClickKeepsWindowsSimplification.info.id)",
                     .simplification(DesktopClickKeepsWindowsSimplification.info.id), mixedModel, [("light", .aqua)],
                     size: SettingsRootView.minimumSize)

        // General as a release build shows it, with the Updates group.
        let detailWidth = SettingsRootView.size.width - SettingsRootView.sidebarWidth
        save("settings-general-release-build-dark", window(
            GeneralSettingsView(updater: .unavailable(), showsUpdatesForPreview: true).frame(width: detailWidth),
            size: CGSize(width: detailWidth, height: 360), defaults: defaults, appearance: .darkAqua))

        // System Access with its details open, as it scrolls in the window.
        for (name, trusted) in [("needs-permission", false), ("allowed", true)] {
            for (look, appearance) in looks {
                let pageModel = model(trusted: trusted)
                save("settings-system-access-details-\(name)-\(look)", window(
                    SystemAccessSettingsView(
                        controller: pageModel.simplifications, helper: pageModel.accessHelper, showsDetails: true)
                        .frame(width: detailWidth),
                    size: CGSize(width: detailWidth, height: trusted ? 480 : 540), defaults: defaults,
                    appearance: appearance))
            }
        }

        // The floating helper beside System Settings: the hint, with the switch drawn off and
        // on (it flips between the two), and the success state. On a plain backdrop, since it
        // floats over whatever is behind it.
        let helperStates: [(String, Bool, Bool?)] = [
            ("hint-switch-off", false, false), ("hint-switch-on", false, true), ("success", true, nil),
        ]
        for (name, success, frozen) in helperStates {
            for (look, appearance) in looks {
                save("access-helper-\(name)-\(look)", window(
                    AccessHelperView(
                        success: success, listedName: "Simpler Mac", icon: NSApp.applicationIconImage,
                        bundleURL: Bundle.main.bundleURL, frozenSwitch: frozen)
                        .padding(28)
                        .background(Color.primary.opacity(0.08)),
                    size: nil, defaults: defaults, appearance: appearance))
            }
        }
        // A copy updated across the rename keeps its old file name, and the list shows that.
        save("access-helper-hint-old-file-name-light", window(
            AccessHelperView(
                success: false, listedName: "mac-simplifying-tweaks", icon: NSApp.applicationIconImage,
                bundleURL: Bundle.main.bundleURL, frozenSwitch: false)
                .padding(28)
                .background(Color.primary.opacity(0.08)),
            size: nil, defaults: defaults, appearance: .aqua))

        // The Apps Menu's panel, as it opens from the Dock: a grid with nothing highlighted, a
        // thing highlighted by the arrow keys, a list, filtered by a search (its first match
        // highlighted), with nothing matching, and with nothing in the menu. On a plain
        // backdrop, since it floats over whatever is behind it.
        let panelStates: [(String, AppsMenuContents, String, Int?, [(String, NSAppearance.Name)])] = [
            ("grid", AppsMenuSamples.panel, "", nil, looks),
            ("highlight", AppsMenuSamples.panel, "", 9, [("light", .aqua)]),
            ("list", AppsMenuSamples.panelAsList, "", nil, [("light", .aqua)]),
            ("filtered", AppsMenuSamples.panel, "ba", nil, [("light", .aqua)]),
            ("nothing-matches", AppsMenuSamples.panel, "zoom", nil, [("light", .aqua)]),
            ("sections-grid", AppsMenuSamples.panelWithSections, "", nil, looks),
            ("sections-list", AppsMenuSamples.panelWithSectionsAsList, "", nil, [("light", .aqua)]),
            ("sections-filtered", AppsMenuSamples.panelWithSections, "e", nil, [("light", .aqua)]),
            ("unfiled-grid", AppsMenuSamples.withUnfiled, "", nil, looks),
            ("unfiled-list", AppsMenuSamples.withUnfiledAsList, "", nil, [("light", .aqua)]),
            ("empty", .empty, "", nil, [("light", .aqua)]),
        ]
        for (name, contents, query, highlighted, styles) in panelStates {
            for (look, appearance) in styles {
                let panelModel = AppsMenuPanelModel(
                    contents: contents, query: query, highlighted: highlighted, open: { _ in }, close: {})
                save("apps-menu-panel-\(name)-\(look)", window(
                    AppsMenuPanelView(model: panelModel, storage: .inMemory)
                        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                        .padding(28)
                        .background(Color.primary.opacity(0.08)),
                    size: nil, defaults: defaults, appearance: appearance))
            }
        }

        // The Add sheet's three parts, with placeholder lists: two apps and a settings page
        // ticked, which the button counts from every part ("Add 3", and "Add 4" with the web
        // page typed in), two apps in the menu, and a search of the settings pages with one in
        // the menu. Then apps that share a name, each with its folder under the name.
        let sheetLibrary = AppsMenuLibrary(previewContents: AppsMenuSamples.page)
        let tickedApps: Set<String> = ["/System/Applications/Messages.app", "/System/Applications/Notes.app"]
        let tickedPages: Set<String> = ["com.apple.settings.PrivacySecurity.extension"]
        let sheets: [(String, AppsMenuAddSheet, [(String, NSAppearance.Name)])] = [
            ("apps", AppsMenuAddSheet(
                library: sheetLibrary, replacing: nil, sources: AppsMenuSamples.sources, part: .apps,
                tickedApps: tickedApps, tickedSettingsPages: tickedPages,
                apps: AppsMenuSamples.indexedApps, settingsPages: AppsMenuSamples.indexedSettingsPages, dismiss: {}), looks),
            ("settings", AppsMenuAddSheet(
                library: sheetLibrary, replacing: nil, sources: AppsMenuSamples.sources, part: .settings, query: "pri",
                tickedApps: tickedApps, tickedSettingsPages: tickedPages,
                apps: AppsMenuSamples.indexedApps, settingsPages: AppsMenuSamples.indexedSettingsPages, dismiss: {}),
             [("light", .aqua)]),
            ("web-page", AppsMenuAddSheet(
                library: sheetLibrary, replacing: nil, sources: AppsMenuSamples.sources, part: .webPage,
                tickedApps: tickedApps, tickedSettingsPages: tickedPages,
                apps: AppsMenuSamples.indexedApps, settingsPages: AppsMenuSamples.indexedSettingsPages,
                address: "example.com/bank", name: "Bank", dismiss: {}), [("light", .aqua)]),
            ("same-name", AppsMenuAddSheet(
                library: sheetLibrary, replacing: nil, sources: AppsMenuSamples.sources, part: .apps, query: "sample",
                tickedApps: ["/Applications/Sample Chat.app"],
                apps: AppsMenuSamples.indexedAppsWithSameNames, dismiss: {}), looks),
        ]
        for (name, sheet, styles) in sheets {
            for (look, appearance) in styles {
                save("apps-menu-add-\(name)-\(look)", window(sheet, size: nil, defaults: defaults, appearance: appearance))
            }
        }

        // Edit Sections, with sections that hold things, one with nothing yet, and Unfiled last.
        for (look, appearance) in looks {
            save("apps-menu-edit-sections-\(look)", window(
                AppsMenuEditSectionsSheet(library: AppsMenuLibrary(previewContents: AppsMenuSamples.pageWithMany), done: {}),
                size: nil, defaults: defaults, appearance: appearance))
        }
        save("apps-menu-edit-sections-none-light", window(
            AppsMenuEditSectionsSheet(library: AppsMenuLibrary(previewContents: AppsMenuSamples.page), done: {}),
            size: nil, defaults: defaults, appearance: .aqua))

        // The menu bar item on and off, on a light and a dark bar.
        save("menubar-icon", image(MenuBarIconStrip(), size: CGSize(width: 520, height: 120)))

        for url in written { print(url.path) }
    }

    /// A view made of AppKit-backed controls (lists, forms, switches), drawn in a window that
    /// is never put on screen. With no size, the view's own fitting size.
    private static func window(
        _ view: some View, size: CGSize?, defaults: UserDefaults, appearance: NSAppearance.Name
    ) -> NSBitmapImageRep? {
        let root = view
            .environment(\.isRenderingPreview, true)
            // A window that is never on screen is never key, and controls in a window that is
            // not key draw without the accent color. Draw them as the frontmost window does.
            .environment(\.controlActiveState, .key)
            .defaultAppStorage(defaults)
            .frame(width: size?.width, height: size?.height)
            // A real window draws its background behind the content. This one is never on
            // screen, so draw it here, or areas without a background come out transparent.
            .background(Color(nsColor: .windowBackgroundColor))
        let hosting = NSHostingView(rootView: root)
        let fitted = size ?? hosting.fittingSize
        hosting.frame = CGRect(origin: .zero, size: fitted)
        let window = RenderWindow(
            contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: fitted),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        // Give SwiftUI a moment to lay out and fill the lists. The window stays off screen.
        for _ in 0..<5 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.contentView = nil
        return rep
    }

    /// A window that says it is key without ever being on screen, so AppKit controls such as
    /// switches draw in the accent color, as they do in the frontmost window.
    private final class RenderWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    /// A pure SwiftUI view, drawn with `ImageRenderer`.
    private static func image(_ view: some View, size: CGSize, scale: CGFloat = 2) -> NSBitmapImageRep? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cgImage)
    }
}

/// The menu bar item on and off, on a light and a dark menu bar, at its real size and larger,
/// for `--render-previews`.
private struct MenuBarIconStrip: View {
    var body: some View {
        VStack(spacing: 0) {
            bar(background: Color(white: 0.93), ink: .black)
            bar(background: Color(white: 0.14), ink: .white)
        }
    }

    private func bar(background: Color, ink: Color) -> some View {
        HStack(spacing: 28) {
            item(isOn: true, "Working", ink)
            item(isOn: false, "Waiting for permission, or all off", ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
    }

    private func item(isOn: Bool, _ caption: String, _ ink: Color) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.image(isOn: isOn))
                .renderingMode(.template)
            Image(nsImage: MenuBarIcon.image(isOn: isOn))
                .renderingMode(.template)
                .resizable()
                .frame(width: MenuBarIconDrawing.size.width * 2, height: MenuBarIconDrawing.size.height * 2)
            Text(caption).font(.system(size: 11))
        }
        .foregroundStyle(ink)
    }
}

/// Placeholder things for the Apps Menu's renders: apps that come with macOS, two web pages at
/// example.com addresses, and two pages of System Settings. The web pages have no picture, so
/// they show their first letter on a plain tile.
@MainActor
enum AppsMenuSamples {
    private static func app(_ name: String, _ id: String, _ section: String? = nil) -> AppsMenuThing {
        AppsMenuThing(
            name: name, kind: .app(.init(path: "/System/Applications/\(name).app", bundleIdentifier: id)), section: section)
    }

    private static func web(_ name: String, _ path: String, _ section: String? = nil) -> AppsMenuThing {
        AppsMenuThing(name: name, kind: .webPage(.init(
            address: "https://example.com/\(path)", browserBundleIdentifier: "com.apple.Safari", browserName: "Safari")),
            section: section)
    }

    private static func settings(_ page: SystemSettingsPage, _ section: String? = nil) -> AppsMenuThing {
        AppsMenuThing(name: page.menuName, kind: .settingsPage(SettingsPage(page)), section: section)
    }

    private static let everyday = "Everyday", onTheWeb = "On the web", settingsSection = "Settings"

    /// The panel with three sections, as drawn, and two things in none, which show last under
    /// "Unfiled".
    static let panelWithSections = AppsMenuContents(
        layout: .grid, sections: [everyday, onTheWeb, settingsSection],
        things: [
            app("Calculator", "com.apple.calculator"),
            app("Mail", "com.apple.mail", everyday), app("Photos", "com.apple.Photos", everyday),
            app("Messages", "com.apple.MobileSMS", everyday), app("FaceTime", "com.apple.FaceTime", everyday),
            app("Calendar", "com.apple.iCal", everyday), app("Notes", "com.apple.Notes", everyday),
            web("Bank", "bank", onTheWeb), web("Doctor", "doctor", onTheWeb),
            settings(.wifi, settingsSection), settings(.printersAndScanners, settingsSection),
            web(remoteDesktop, "remote"),
        ])

    /// Made-up long names: a little too long for one line under an icon in the panel, too long
    /// for one line there and in Settings, and far too long for two lines, which is cut in the
    /// middle of the second.
    static let codeStudio = "Example Code Studio", remoteDesktop = "Example Remote Desktop Beta",
        remoteDesktopConnection = "Example Remote Desktop Connection Beta"

    /// Apps that can open a new window or tab: Google Chrome set to a new window and iTerm2 to
    /// a new tab, beside an app with no choice and a web page.
    static var newWindowsAsList: AppsMenuContents {
        AppsMenuContents(layout: .list, things: [
            app("Mail", "com.apple.mail"),
            AppsMenuThing(name: "Google Chrome", kind: .app(.init(
                path: "/Applications/Google Chrome.app", bundleIdentifier: "com.google.Chrome", whenClicked: .newWindow))),
            AppsMenuThing(name: "iTerm2", kind: .app(.init(
                path: "/Applications/iTerm.app", bundleIdentifier: "com.googlecode.iterm2", whenClicked: .newTab))),
            web("Bank", "bank"),
        ])
    }

    /// A small menu with two sections and things in none, so "Unfiled" shows last without
    /// scrolling, with long names beside short ones.
    static let withUnfiled = AppsMenuContents(
        layout: .grid, sections: [everyday, onTheWeb],
        things: [
            app("Calculator", "com.apple.calculator"), app("Mail", "com.apple.mail", everyday),
            app("Calendar", "com.apple.iCal", everyday), web(codeStudio, "code", everyday),
            web("Bank", "bank", onTheWeb), web(remoteDesktop, "remote"),
        ])

    static var withUnfiledAsList: AppsMenuContents {
        AppsMenuContents(layout: .list, sections: withUnfiled.sections, things: withUnfiled.things)
    }

    /// The Settings page with many things: more than the things area holds in the window's
    /// first size, a section with nothing in it yet, long names, and things in no section.
    static let pageWithMany = AppsMenuContents(
        layout: .grid, sections: [everyday, onTheWeb, settingsSection, "Family"],
        things: [
            app("Calculator", "com.apple.calculator"), web(remoteDesktop, "remote"),
            app("Mail", "com.apple.mail", everyday), app("Photos", "com.apple.Photos", everyday),
            app("Messages", "com.apple.MobileSMS", everyday), app("FaceTime", "com.apple.FaceTime", everyday),
            app("Calendar", "com.apple.iCal", everyday), app("Notes", "com.apple.Notes", everyday),
            app("Maps", "com.apple.Maps", everyday), app("Weather", "com.apple.weather", everyday),
            web("Bank", "bank", onTheWeb), web("Doctor", "doctor", onTheWeb), web(codeStudio, "code", onTheWeb),
            settings(.wifi, settingsSection), settings(.printersAndScanners, settingsSection),
            settings(.displays, settingsSection), settings(.sound, settingsSection),
        ])

    static var pageWithManyAsList: AppsMenuContents {
        AppsMenuContents(layout: .list, sections: pageWithMany.sections, things: pageWithMany.things)
    }

    static var panelWithSectionsAsList: AppsMenuContents {
        AppsMenuContents(layout: .list, sections: panelWithSections.sections, things: panelWithSections.things)
    }

    /// The Settings page with sections, and one thing in none, which comes last, under
    /// "Unfiled".
    static let pageWithSections = AppsMenuContents(
        layout: .grid, sections: [everyday, onTheWeb, settingsSection],
        things: [
            app("Calculator", "com.apple.calculator"), app("Mail", "com.apple.mail", everyday),
            app("Calendar", "com.apple.iCal", everyday), web("Bank", "bank", onTheWeb), web("Doctor", "doctor", onTheWeb),
            settings(.wifi, settingsSection), settings(.printersAndScanners, settingsSection),
        ])

    static var pageWithSectionsAsList: AppsMenuContents {
        AppsMenuContents(layout: .list, sections: pageWithSections.sections, things: pageWithSections.things)
    }

    /// The Add sheet's lists: apps that come with macOS, and a few pages of System Settings.
    static let indexedApps: [IndexedApp] = AppsMenuAppIndex.listed(
        [("Calculator", "com.apple.calculator"), ("Calendar", "com.apple.iCal"), ("FaceTime", "com.apple.FaceTime"),
         ("Mail", "com.apple.mail"), ("Maps", "com.apple.Maps"), ("Messages", "com.apple.MobileSMS"),
         ("Notes", "com.apple.Notes"), ("Photos", "com.apple.Photos"), ("Weather", "com.apple.weather")]
            .map { IndexedApp(name: $0.0, path: "/System/Applications/\($0.0).app", bundleIdentifier: $0.1) })

    /// The list with made-up apps that share a name: one in Applications and one in a web
    /// browser's folder of web apps, and one in Applications and one in Utilities, beside one
    /// whose name is its own. None of them exists, so each shows the plain app icon.
    static let indexedAppsWithSameNames: [IndexedApp] = AppsMenuAppIndex.listed(indexedApps + [
        IndexedApp(name: "Sample Chat", path: "/Applications/Sample Chat.app", bundleIdentifier: "com.example.chat"),
        IndexedApp(
            name: "Sample Chat", path: "/Users/placeholder/Applications/Chrome Apps.localized/Sample Chat.app",
            bundleIdentifier: "com.example.chat.webapp"),
        IndexedApp(name: "Sample Notes", path: "/Applications/Sample Notes.app", bundleIdentifier: "com.example.notes"),
        IndexedApp(
            name: "Sample Notes", path: "/Applications/Utilities/Sample Notes.app", bundleIdentifier: "com.example.notes.old"),
        IndexedApp(name: "Sample Paint", path: "/Applications/Sample Paint.app", bundleIdentifier: "com.example.paint"),
    ])

    static let indexedSettingsPages: [IndexedSettingsPage] = SettingsPageIndex.listed(
        SystemSettingsPage.allCases.map { IndexedSettingsPage(extensionID: $0.settingsExtension, name: $0.name) }
            + [IndexedSettingsPage(extensionID: "com.apple.settings.PrivacySecurity.extension", name: "Privacy & Security")])

    /// Placeholder sources for the Add sheet: the lists above, Safari as the one browser, and
    /// no network.
    static let sources = AppsMenuAddSources(
        apps: { await MainActor.run { indexedApps } },
        settingsPages: { await MainActor.run { indexedSettingsPages } },
        browsers: { [AppsMenuOpener.Browser(bundleIdentifier: "com.apple.Safari", name: "Safari")] },
        title: { _ in nil })

    static let page = AppsMenuContents(layout: .grid, things: [
        app("Mail", "com.apple.mail"), app("Calendar", "com.apple.iCal"), web("Bank", "bank"), web("Doctor", "doctor"),
        settings(.wifi), settings(.printersAndScanners),
    ])

    static var pageAsList: AppsMenuContents { AppsMenuContents(layout: .list, things: page.things) }

    static let panel = AppsMenuContents(layout: .grid, things: [
        app("Mail", "com.apple.mail"), app("Photos", "com.apple.Photos"), app("Messages", "com.apple.MobileSMS"),
        app("FaceTime", "com.apple.FaceTime"), app("Calendar", "com.apple.iCal"), app("Notes", "com.apple.Notes"),
        web("Bank", "bank"), web("Doctor", "doctor"), app("Weather", "com.apple.weather"), longName,
        settings(.wifi), settings(.printersAndScanners), web(codeStudio, "code"), web(remoteDesktop, "remote"),
        web(remoteDesktopConnection, "connect"),
    ])

    /// A thing with a long name, which must fit under its icon in the grid: Google Chrome with
    /// its own icon where it is installed, else a web page of that name, on a letter tile.
    private static var longName: AppsMenuThing {
        let path = "/Applications/Google Chrome.app"
        if FileManager.default.fileExists(atPath: path) {
            return AppsMenuThing(name: "Google Chrome", kind: .app(.init(path: path, bundleIdentifier: "com.google.Chrome")))
        }
        return web("Google Chrome", "browser")
    }

    static var panelAsList: AppsMenuContents { AppsMenuContents(layout: .list, things: panel.things) }
}
