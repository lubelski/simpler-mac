import Foundation
import Testing
@testable import SimplerMacCore

@Suite struct AppsMenuAddPlanTests {
    private let apps = [
        IndexedApp(name: "Calendar", path: "/System/Applications/Calendar.app", bundleIdentifier: "com.example.calendar"),
        IndexedApp(name: "Mail", path: "/System/Applications/Mail.app", bundleIdentifier: "com.example.mail"),
        IndexedApp(name: "Notes", path: "/System/Applications/Notes.app", bundleIdentifier: "com.example.notes"),
    ]
    private let pages = [
        IndexedSettingsPage(extensionID: "com.apple.Sound-Settings.extension", name: "Sound"),
        IndexedSettingsPage(extensionID: SystemSettingsPage.printersAndScanners.settingsExtension, name: "Printers & Scanners"),
        IndexedSettingsPage(extensionID: "com.apple.Lock-Screen-Settings.extension", name: "Lock Screen"),
        IndexedSettingsPage(extensionID: SystemSettingsPage.wifi.settingsExtension, name: "Wi-Fi"),
    ]
    private let bank = AppsMenuAddPlan.WebPageDraft(
        address: URL(string: "https://example.com/bank")!, name: "Bank",
        browserBundleIdentifier: "com.apple.Safari", browserName: "Safari")

    @Test func ticksInEveryPartAreAddedAndCountedTogether() {
        // Two apps ticked, then three settings pages: the button says five and adds five.
        var plan = AppsMenuAddPlan()
        plan.tick("/System/Applications/Notes.app", in: .apps)
        plan.tick("/System/Applications/Mail.app", in: .apps)
        for page in pages.prefix(3) { plan.tick(page.extensionID, in: .settings) }
        let new = plan.newThings(apps: apps, settingsPages: pages)
        #expect(new.map(\.name) == ["Mail", "Notes", "Sound", "Printers", "Lock Screen"])
        #expect(plan.buttonTitle(count: new.count) == "Add 5")
    }

    @Test func aWebPageWithAValidAddressIsAddedWithTheTicks() {
        var plan = AppsMenuAddPlan(tickedApps: ["/System/Applications/Mail.app"], tickedSettingsPages: [pages[0].extensionID])
        plan.webPage = bank
        let new = plan.newThings(apps: apps, settingsPages: pages)
        #expect(new.map(\.name) == ["Mail", "Sound", "Bank"])
        #expect(new.last?.kind == .webPage(.init(
            address: "https://example.com/bank", browserBundleIdentifier: "com.apple.Safari", browserName: "Safari")))
        #expect(plan.buttonTitle(count: new.count) == "Add 3")
        // Without a web address, only the ticks.
        plan.webPage = nil
        #expect(plan.newThings(apps: apps, settingsPages: pages).count == 2)
    }

    @Test func aWebPageWithNoNameIsNamedForItsHost() {
        var draft = bank
        draft.name = "  "
        let new = AppsMenuAddPlan(webPage: draft).newThings(apps: [], settingsPages: [])
        #expect(new.map(\.name) == ["example.com"])
    }

    @Test func nothingPendingLeavesTheButtonPlain() {
        let plan = AppsMenuAddPlan()
        #expect(plan.newThings(apps: apps, settingsPages: pages).isEmpty)
        #expect(plan.buttonTitle(count: 0) == "Add")
        #expect(AppsMenuAddPlan(webPage: bank).buttonTitle(count: 1) == "Add 1")
    }

    @Test func aSecondClickUnticks() {
        var plan = AppsMenuAddPlan()
        plan.tick("/System/Applications/Mail.app", in: .apps)
        plan.tick("/System/Applications/Mail.app", in: .apps)
        #expect(plan.tickedApps.isEmpty)
        #expect(!plan.isTicked("/System/Applications/Mail.app", in: .apps))
    }

    @Test func aTickWhoseRowIsNotListedAddsNothing() {
        let plan = AppsMenuAddPlan(tickedApps: ["/Applications/Gone.app"], tickedSettingsPages: ["gone"])
        #expect(plan.newThings(apps: apps, settingsPages: pages).isEmpty)
    }

    @Test func changingPicksOneRowOfItsOwnPart() {
        var plan = AppsMenuAddPlan(changing: .settings)
        plan.tick(pages[0].extensionID, in: .settings)
        plan.tick(pages[1].extensionID, in: .settings)
        #expect(plan.tickedSettingsPages == [pages[1].extensionID])
        plan.webPage = bank
        let new = plan.newThings(apps: apps, settingsPages: pages)
        #expect(new.map(\.name) == ["Printers"])
        #expect(plan.buttonTitle(count: new.count) == "Change")
        // A second click on the picked row picks nothing.
        plan.tick(pages[1].extensionID, in: .settings)
        #expect(plan.newThings(apps: apps, settingsPages: pages).isEmpty)
        #expect(plan.buttonTitle(count: 0) == "Change")
    }

    @Test func changingAWebPageTakesOnlyTheWebPage() {
        var plan = AppsMenuAddPlan(changing: .webPage, tickedApps: ["/System/Applications/Mail.app"])
        plan.webPage = bank
        #expect(plan.newThings(apps: apps, settingsPages: pages).map(\.name) == ["Bank"])
    }

    @Test func anAppChosenElsewhereJoinsTheTicks() {
        var plan = AppsMenuAddPlan(tickedApps: ["/System/Applications/Mail.app"])
        plan.select("/Volumes/Disk/Other.app", in: .apps)
        plan.select("/Volumes/Disk/Other.app", in: .apps)
        #expect(plan.tickedApps == ["/System/Applications/Mail.app", "/Volumes/Disk/Other.app"])
        var changing = AppsMenuAddPlan(changing: .apps, tickedApps: ["/System/Applications/Mail.app"])
        changing.select("/Volumes/Disk/Other.app", in: .apps)
        #expect(changing.tickedApps == ["/Volumes/Disk/Other.app"])
    }
}

@Suite struct AppsMenuAppLocationsTests {
    private let home = "/Users/someone"

    private func app(_ name: String, _ path: String) -> IndexedApp {
        IndexedApp(name: name, path: path, bundleIdentifier: nil)
    }

    @Test func onlyRowsThatShareANameSayWhereTheyAre() {
        let apps = [
            app("Tailscale", "/Applications/Tailscale.app"),
            app("Tailscale", "/Users/someone/Applications/Chrome Apps.localized/Tailscale.app"),
            app("Mail", "/System/Applications/Mail.app"),
        ]
        #expect(AppsMenuAppLocations.labels(for: apps, home: home) == [
            "/Applications/Tailscale.app": "Applications",
            "/Users/someone/Applications/Chrome Apps.localized/Tailscale.app": "Chrome Apps",
        ])
    }

    @Test func namesMatchIgnoringCase() {
        let apps = [app("Notes", "/Applications/Notes.app"), app("notes ", "/Applications/Utilities/notes.app")]
        #expect(AppsMenuAppLocations.labels(for: apps, home: home) == [
            "/Applications/Notes.app": "Applications", "/Applications/Utilities/notes.app": "Utilities",
        ])
    }

    @Test func foldersOfOneNameAreToldApartByTheFoldersAbove() {
        let apps = [
            app("Chat", "/Applications/Chat.app"),
            app("Chat", "/Users/someone/Applications/Chat.app"),
            app("Chat", "/Users/someone/Applications/Chrome Apps.localized/Chat.app"),
        ]
        #expect(AppsMenuAppLocations.labels(for: apps, home: home) == [
            "/Applications/Chat.app": "Applications",
            "/Users/someone/Applications/Chat.app": "Home › Applications",
            "/Users/someone/Applications/Chrome Apps.localized/Chat.app": "Chrome Apps",
        ])
    }

    @Test func foldersThatStillLookTheSameShowTheirPath() {
        let apps = [app("Chat", "/Applications/Web.localized/Chat.app"), app("Chat", "/Applications/Web/Chat.app")]
        #expect(AppsMenuAppLocations.labels(for: apps, home: home) == [
            "/Applications/Web.localized/Chat.app": "/Applications/Web.localized",
            "/Applications/Web/Chat.app": "/Applications/Web",
        ])
    }

    @Test func theFindersNamesAreUsedWhenGiven() {
        let apps = [app("Chat", "/Applications/Chat.app"), app("Chat", "/Applications/Utilities/Chat.app")]
        let labels = AppsMenuAppLocations.labels(for: apps, home: home) { path in
            path.hasSuffix("Utilities") ? "Dienstprogramme" : "Programme"
        }
        #expect(labels == ["/Applications/Chat.app": "Programme", "/Applications/Utilities/Chat.app": "Dienstprogramme"])
    }
}

/// The Info.plist attributes below are copied from the extensions on macOS 27.2, in
/// `/System/Library/ExtensionKit/Extensions`.
@Suite struct SettingsPageShowingTests {
    private func info(_ id: String, _ settings: [String: Any], display: String? = nil) -> [String: Any] {
        var settings = settings
        settings["allowsXAppleSystemPreferencesURLScheme"] = true
        var info: [String: Any] = [
            "CFBundleIdentifier": id,
            "EXAppExtensionAttributes": [
                "EXExtensionPointIdentifier": SettingsPageIndex.extensionPoint, "SettingsExtensionAttributes": settings,
            ] as [String: Any],
        ]
        if let display { info["CFBundleDisplayName"] = display }
        return info
    }

    /// PowerPreferences.appex.
    private var power: [String: Any] {
        info("com.apple.Battery-Settings.extension", ["representations": [
            ["predicate": "powersource.battery != YES", "sidebar-name": "ENERGY_SAVER_PREF_TITLE",
             "sidebar-uuid": "BatteryPreferences"],
            ["predicate": "powersource.battery == YES", "sidebar-name": "BATTERY_PREF_TITLE",
             "sidebar-uuid": "BatteryPreferences"],
        ]], display: "PowerPreferences")
    }

    /// CDs & DVDs Settings Extension.appex.
    private var discs: [String: Any] {
        info("com.apple.CD-DVD-Settings.extension", ["providesAvailabilityCheck": true, "representations": [
            ["predicate": "device.cddvd == YES"],
            ["predicate": "device.cddvd != YES", "hidden": true],
        ]], display: "CDs & DVDs")
    }

    /// Touch ID & Password.appex.
    private var touchID: [String: Any] {
        info("com.apple.Touch-ID-Settings.extension", ["representations": [
            ["predicate": "user.isguest == YES", "hidden": true],
            ["predicate": "device.touchID != YES", "sidebar-name": "Login Password"],
            ["predicate": "device.touchID == YES", "sidebar-name": "Touch ID & Password"],
        ]])
    }

    /// GameControllerMacSettings.appex.
    private var gameControllers: [String: Any] {
        let preference = [["domain": "com.apple.GameController", "key": "showGCPrefsPane"]]
        return info("com.apple.Game-Controller-Settings.extension", ["representations": [
            ["predicate": "showGCPrefsPane == YES", "values_from_preferences": preference],
            ["predicate": "showGCPrefsPane != YES", "values_from_preferences": preference, "hidden": true],
        ]], display: "Game Controllers")
    }

    private let words = ["ENERGY_SAVER_PREF_TITLE": "Energy", "BATTERY_PREF_TITLE": "Battery"]

    private func conditions(_ facts: [String: Bool], preferences: [String: Bool] = [:]) -> SettingsPageConditions {
        SettingsPageConditions(facts: facts, preference: { domain, key in preferences["\(domain) \(key)"] })
    }

    private func page(_ info: [String: Any], _ conditions: SettingsPageConditions) -> IndexedSettingsPage? {
        SettingsPageIndex.page(info: info, localizedName: nil, localize: { words[$0] }, conditions: conditions)
    }

    @Test func theBatteryPageIsEnergyOnAMacWithoutABattery() {
        let desktop = page(power, conditions([SettingsPageConditions.Fact.battery: false]))
        #expect(desktop?.name == "Energy")
        #expect(desktop?.menuName == "Energy")
        let laptop = page(power, conditions([SettingsPageConditions.Fact.battery: true]))
        #expect(laptop?.name == "Battery")
        #expect(laptop?.menuName == "Battery")
    }

    @Test func aKnownPagesShortNameStaysWhenItsNameIsTheSame() {
        let wifi = IndexedSettingsPage(extensionID: SystemSettingsPage.wifi.settingsExtension, name: "Wi\u{2011}Fi")
        #expect(wifi.menuName == "Wi-Fi")
        let updates = IndexedSettingsPage(extensionID: SystemSettingsPage.softwareUpdate.settingsExtension, name: "Software Update")
        #expect(updates.menuName == "Updates")
    }

    @Test func aFormNameWithNoWordsIsNotShownAsAKey() {
        // A key in capitals with no words in the table falls back to the page's usual name.
        let named = SettingsPageIndex.page(
            info: power, localizedName: nil, conditions: conditions([SettingsPageConditions.Fact.battery: false]))
        #expect(named?.name == "Battery")
    }

    @Test func cdsAndDVDsIsLeftOutWithoutADrive() {
        #expect(page(discs, conditions([SettingsPageConditions.Fact.opticalDrive: false])) == nil)
        #expect(page(discs, conditions([SettingsPageConditions.Fact.opticalDrive: true]))?.extensionID
            == "com.apple.CD-DVD-Settings.extension")
    }

    @Test func touchIDAndPasswordIsLoginPasswordWithoutTouchID() {
        let facts = SettingsPageConditions.Fact.self
        #expect(page(touchID, conditions([facts.guest: false, facts.touchID: false]))?.name == "Login Password")
        #expect(page(touchID, conditions([facts.guest: false, facts.touchID: true]))?.name == "Touch ID & Password")
        // The first form that holds wins: the guest user has neither.
        #expect(page(touchID, conditions([facts.guest: true, facts.touchID: true])) == nil)
    }

    @Test func aConditionOnAPreferenceReadsItAndAnUnsetOneIsNo() {
        #expect(page(gameControllers, conditions([:])) == nil)
        #expect(page(gameControllers, conditions([:], preferences: ["com.apple.GameController showGCPrefsPane": true]))?.name
            == "Game Controllers")
        #expect(page(gameControllers, conditions([:], preferences: ["com.apple.GameController showGCPrefsPane": false])) == nil)
    }

    /// TrackpadExtension.appex.
    private var trackpad: [String: Any] {
        info("com.apple.Trackpad-Settings.extension", ["providesAvailabilityCheck": true, "representations": [
            ["predicate": "device.trackpad == YES"], ["predicate": "device.trackpad != YES", "hidden": true],
        ]], display: "Trackpad")
    }

    @Test func trackpadIsLeftOutWithoutATrackpad() {
        let fact = SettingsPageConditions.Fact.trackpad
        #expect(page(trackpad, conditions([fact: false])) == nil)
        #expect(page(trackpad, conditions([fact: true]))?.name == "Trackpad")
    }

    /// A Mac mini with a mouse: no battery, no device marked as a trackpad, a mouse's usages.
    @Test func whetherTheMacHasATrackpad() {
        let mouse: [(page: Int, usage: Int)] = [(1, 2), (1, 1), (1, 6), (12, 1)]
        #expect(!SettingsPageConditions.hasTrackpad(hasBattery: false, devicesMarkedTrackpad: 0, hidUsagePairs: mouse))
        #expect(!SettingsPageConditions.hasTrackpad(hasBattery: false, devicesMarkedTrackpad: 0, hidUsagePairs: []))
        // Every Mac laptop has a trackpad.
        #expect(SettingsPageConditions.hasTrackpad(hasBattery: true, devicesMarkedTrackpad: 0, hidUsagePairs: []))
        // A Magic Trackpad, marked by its driver.
        #expect(SettingsPageConditions.hasTrackpad(hasBattery: false, devicesMarkedTrackpad: 1, hidUsagePairs: mouse))
        // A touch pad that says so in its usages (Digitizer, Touch Pad), but not a touch screen.
        #expect(SettingsPageConditions.hasTrackpad(hasBattery: false, devicesMarkedTrackpad: 0, hidUsagePairs: mouse + [(0x0D, 0x05)]))
        #expect(!SettingsPageConditions.hasTrackpad(hasBattery: false, devicesMarkedTrackpad: 0, hidUsagePairs: [(0x0D, 0x04)]))
    }

    /// HeadphoneSettingsExtension.appex has no forms: it shows a page for each pair of Apple
    /// headphones connected, which cannot be read without the Bluetooth permission, so it stays.
    @Test func headphonesStaysInTheList() {
        let headphones = info("com.apple.HeadphoneSettings", ["hasPersonalities": true], display: "HeadphoneSettingsExtension")
        #expect(page(headphones, conditions([SettingsPageConditions.Fact.trackpad: false]))?.name == "Headphones")
    }

    @Test func aFactThatIsNotKnownKeepsThePageUnderItsUsualName() {
        // As for the Mouse page, whose fact is not checked.
        #expect(page(discs, .unknown)?.extensionID == "com.apple.CD-DVD-Settings.extension")
        #expect(page(power, .unknown)?.name == "Battery")
        let mouse = info("com.apple.Mouse-Settings.extension", ["representations": [
            ["predicate": "device.mouse == YES"], ["predicate": "device.mouse != YES", "hidden": true],
        ]], display: "Mouse")
        #expect(page(mouse, conditions([SettingsPageConditions.Fact.battery: false]))?.name == "Mouse")
    }

    @Test func conditionsAreOneFactComparedWithYesOrNo() {
        let facts: [String: Bool] = ["a.b": true, "c": false]
        #expect(SettingsPageIndex.evaluate("a.b == YES") { facts[$0] } == true)
        #expect(SettingsPageIndex.evaluate("a.b != YES") { facts[$0] } == false)
        #expect(SettingsPageIndex.evaluate(" c==NO ") { facts[$0] } == true)
        #expect(SettingsPageIndex.evaluate("c != NO") { facts[$0] } == false)
        #expect(SettingsPageIndex.evaluate("unknown == YES") { facts[$0] } == nil)
        #expect(SettingsPageIndex.evaluate("a.b == YES AND c == NO") { facts[$0] } == nil)
        #expect(SettingsPageIndex.evaluate("a.b > 1") { facts[$0] } == nil)
    }

    @Test func aPageWithoutFormsOrWhoseFormsAllFailIsShownOrHidden() {
        #expect(SettingsPageIndex.showing(settings: [:], conditions: .unknown) == .shown(nameKey: nil))
        let none: [String: Any] = ["representations": [["predicate": "x == YES"]]]
        #expect(SettingsPageIndex.showing(settings: none, conditions: conditions(["x": false])) == .hidden)
        #expect(SettingsPageIndex.showing(settings: none, conditions: .unknown) == .unsettled)
    }
}
