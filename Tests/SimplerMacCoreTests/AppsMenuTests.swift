import CoreGraphics
import Foundation
import Testing
@testable import SimplerMacCore

private let mail = AppsMenuThing(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Mail",
    kind: .app(.init(path: "/System/Applications/Mail.app", bundleIdentifier: "com.apple.mail")))
private let bank = AppsMenuThing(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Bank",
    kind: .webPage(.init(address: "https://example.com/bank", browserBundleIdentifier: "com.apple.Safari", browserName: "Safari")))
private let wifi = AppsMenuThing(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Wi-Fi", kind: .settingsPage(SettingsPage(.wifi)))
private let doctor = AppsMenuThing(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "Doctor",
    kind: .webPage(.init(address: "https://example.com/doctor", browserBundleIdentifier: "com.google.Chrome", browserName: "Chrome")))

@Suite struct AppsMenuListTests {
    @Test func theSimplificationReadsAsDrawn() {
        let info = AppsMenu.info
        #expect(info.id == "apps-menu")
        #expect(info.name == "Put an Apps Menu in the Dock")
        #expect(info.shortName == "Apps Menu")
        #expect(info.summary == "One icon beside the Finder opens the apps, web pages and settings in everyday use.")
        #expect(!info.needsAccessibility)
        #expect(!info.isOnByDefault)
    }

    @Test func itsStateWordsSayWhetherTheIconIsInTheDock() {
        #expect(AppsMenu.info.stateText(for: .on) == "In the Dock")
        #expect(AppsMenu.info.stateText(for: .off) == "Not in the Dock")
        #expect(AppsMenu.info.stateText(for: .waitingForPermission) == "Waiting for permission")
    }

    @Test func theListRoundTripsThroughItsFile() throws {
        let contents = AppsMenuContents(layout: .list, things: [mail, bank, wifi, doctor])
        let data = try contents.encoded()
        #expect(AppsMenuContents.decoded(from: data) == contents)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"version\" : 1"))
        #expect(text.contains("\"kind\" : \"webPage\""))
        #expect(text.contains("\"settingsPage\" : \"wifi\""))
    }

    @Test func aMissingOrBrokenFileReadsAsAnEmptyGrid() {
        #expect(AppsMenuContents.decoded(from: nil) == .empty)
        #expect(AppsMenuContents.decoded(from: Data("not json".utf8)) == .empty)
        #expect(AppsMenuContents.empty.layout == .grid)
        #expect(AppsMenuContents.empty.things.isEmpty)
    }

    /// A later version may add a kind, such as a folder. This copy leaves that one thing out
    /// and keeps the rest, in order.
    @Test func aThingThatCannotBeReadIsLeftOutAndTheRestKept() throws {
        let json = """
            {"version": 2, "layout": "list", "things": [
              {"id": "00000000-0000-0000-0000-000000000001", "name": "Mail", "kind": "app",
               "app": {"path": "/System/Applications/Mail.app", "bundleIdentifier": "com.apple.mail"}},
              {"id": "00000000-0000-0000-0000-000000000009", "name": "Photos folder", "kind": "folder",
               "folder": {"path": "/Users/someone/Pictures"}},
              {"id": "00000000-0000-0000-0000-000000000008", "name": "Gone page", "kind": "settingsPage",
               "settingsPage": "noSuchPage"},
              {"id": "00000000-0000-0000-0000-000000000003", "name": "Wi-Fi", "kind": "settingsPage",
               "settingsPage": "wifi"}
            ]}
            """
        let contents = AppsMenuContents.decoded(from: Data(json.utf8))
        #expect(contents.layout == .list)
        #expect(contents.things == [mail, wifi])
    }

    @Test func anUnknownLayoutFallsBackToTheGrid() {
        let json = #"{"layout": "carousel", "things": []}"#
        #expect(AppsMenuContents.decoded(from: Data(json.utf8)).layout == .grid)
    }

    @Test func anAppWithoutABundleIDStillReads() throws {
        let thing = AppsMenuThing(name: "Tool", kind: .app(.init(path: "/Applications/Tool.app", bundleIdentifier: nil)))
        let contents = AppsMenuContents(things: [thing])
        #expect(AppsMenuContents.decoded(from: try contents.encoded()) == contents)
    }

    @Test func eachKindSaysWhatItIs() {
        #expect(mail.kindDescription == "App")
        #expect(bank.kindDescription == "Web page, opens in Safari")
        #expect(doctor.kindDescription == "Web page, opens in Chrome")
        #expect(wifi.kindDescription == "Page of System Settings")
    }

    @Test func aWebPageTileShowsTheNamesFirstLetter() {
        #expect(bank.initial == "B")
        #expect(AppsMenuThing(name: "  garden club", kind: bank.kind).initial == "G")
        #expect(AppsMenuThing(name: "", kind: bank.kind).initial == "?")
    }

    @Test func theCountReadsInWords() {
        #expect(AppsMenuWords.count(0) == "Empty")
        #expect(AppsMenuWords.count(1) == "1 thing")
        #expect(AppsMenuWords.count(6) == "6 things")
    }

    @Test func everySettingsPageOpensThroughSystemSettings() {
        for page in SystemSettingsPage.allCases {
            #expect(page.address.scheme == "x-apple.systempreferences")
            #expect(page.address.absoluteString.hasSuffix(page.settingsExtension))
            #expect(!page.name.isEmpty)
        }
        #expect(SystemSettingsPage.wifi.address.absoluteString == "x-apple.systempreferences:com.apple.wifi-settings-extension")
        #expect(SystemSettingsPage.printersAndScanners.settingsExtension == "com.apple.Print-Scan-Settings.extension")
        #expect(Set(SystemSettingsPage.allCases.map(\.settingsExtension)).count == SystemSettingsPage.allCases.count)
        #expect(SystemSettingsPage.printersAndScanners.menuName == "Printers")
        #expect(SystemSettingsPage.wifi.menuName == "Wi-Fi")
        // Short enough to fit under an icon in the panel's grid.
        #expect(SystemSettingsPage.allCases.allSatisfy { $0.menuName.count <= 13 })
    }
}

@Suite struct AppsMenuFilterTests {
    private let things = [mail, bank, wifi, doctor]

    @Test func anEmptySearchShowsEverythingInOrder() {
        #expect(AppsMenuFilter.matches(things, query: "") == things)
        #expect(AppsMenuFilter.matches(things, query: "   ") == things)
    }

    @Test func typingKeepsTheNamesThatHoldIt() {
        #expect(AppsMenuFilter.matches(things, query: "ba") == [bank])
        #expect(AppsMenuFilter.matches(things, query: "BA") == [bank])
        #expect(AppsMenuFilter.matches(things, query: " ba ") == [bank])
        // Anywhere in the name, not only at its start.
        #expect(AppsMenuFilter.matches(things, query: "fi") == [wifi])
        #expect(AppsMenuFilter.matches(things, query: "a") == [mail, bank])
    }

    @Test func accentsDoNotMatter() {
        let cafe = AppsMenuThing(name: "Café", kind: bank.kind)
        #expect(AppsMenuFilter.matches([cafe], query: "cafe") == [cafe])
    }

    @Test func returnOpensTheFirstMatch() {
        #expect(AppsMenuFilter.firstMatch(things, query: "o") == doctor)
        #expect(AppsMenuFilter.firstMatch(things, query: "") == mail)
        #expect(AppsMenuFilter.firstMatch(things, query: "zoom") == nil)
        #expect(AppsMenuFilter.firstMatch([], query: "") == nil)
    }

    @Test func nothingMatchingSaysWhatWasTyped() {
        #expect(AppsMenuFilter.matches(things, query: "zoom").isEmpty)
        #expect(AppsMenuWords.nothingMatches("zoom") == "Nothing in the Apps Menu matches “zoom”.")
        #expect(AppsMenuWords.nothingMatches(" zoom ") == "Nothing in the Apps Menu matches “zoom”.")
    }
}

@Suite struct WebAddressTests {
    @Test func aSchemeIsAddedWhenNoneIsTyped() {
        #expect(WebAddress.normalized("example.com/bank")?.absoluteString == "https://example.com/bank")
        #expect(WebAddress.normalized("  https://example.com  ")?.absoluteString == "https://example.com")
        #expect(WebAddress.normalized("http://example.com")?.absoluteString == "http://example.com")
    }

    @Test func textThatIsNotAWebAddressIsRefused() {
        #expect(WebAddress.normalized("") == nil)
        #expect(WebAddress.normalized("my bank") == nil)
        #expect(WebAddress.normalized("bank") == nil)
        #expect(WebAddress.normalized("ftp://example.com") == nil)
        #expect(WebAddress.normalized("file:///etc/hosts") == nil)
        #expect(WebAddress.normalized("https://.com") == nil)
    }

    @Test func anUnnamedPageIsNamedForItsHost() {
        #expect(WebAddress.suggestedName(for: URL(string: "https://www.example.com/a")!) == "example.com")
        #expect(WebAddress.suggestedName(for: URL(string: "https://bank.example.com")!) == "bank.example.com")
    }
}

/// The Dock's kept apps in memory. Never the real Dock.
@MainActor
private final class FakeDockAppsStore: DockAppsStore {
    var apps: [Any]?
    var writes = 0
    init(_ apps: [Any]?) { self.apps = apps }
    func readApps() -> [Any]? { apps }
    func writeApps(_ apps: [Any]) {
        self.apps = apps
        writes += 1
    }
}

@Suite struct AppsMenuDockTileTests {
    private let helper = URL(filePath: "/Applications/Simpler Mac.app/Contents/Helpers/Apps Menu.app", directoryHint: .isDirectory)

    /// An app as the Dock itself keeps it, with the fields the Dock adds.
    private func dockEntry(_ name: String, guid: Int) -> [String: Any] {
        [
            "GUID": guid,
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": "com.example.\(name.lowercased())",
                "dock-extra": false,
                "file-data": ["_CFURLString": "file:///Applications/\(name).app/", "_CFURLStringType": 15],
                "file-label": name,
                "file-mod-date": 3870716044,
                "file-type": 41,
                "is-beta": false,
            ] as [String: Any],
        ]
    }

    private var others: [Any] {
        [dockEntry("Writer", guid: 1), dockEntry("Mailer", guid: 2), ["tile-type": "spacer-tile", "tile-data": [:] as [String: Any]]]
    }

    private func same(_ left: [Any], _ right: [Any]) -> Bool {
        (left as NSArray).isEqual(to: right)
    }

    @Test func theTileIsAddedFirstAndEverythingElseStaysAsItWas() throws {
        let changed = try #require(AppsMenuDockTile.adding(helperURL: helper, to: others))
        #expect(changed.count == others.count + 1)
        #expect(AppsMenuDockTile.isAppsMenuTile(changed[0]))
        #expect(same(Array(changed.dropFirst()), others))
        let data = try #require((changed[0] as? [String: Any])?["tile-data"] as? [String: Any])
        #expect(data["bundle-identifier"] as? String == "dev.lubelski.simpler-mac.apps-menu")
        #expect(data["file-label"] as? String == "Apps Menu")
        let file = try #require(data["file-data"] as? [String: Any])
        #expect(file["_CFURLString"] as? String == helper.absoluteString)
    }

    @Test func nothingIsAddedWhenTheTileIsThere() throws {
        let once = try #require(AppsMenuDockTile.adding(helperURL: helper, to: others))
        #expect(AppsMenuDockTile.adding(helperURL: helper, to: once) == nil)
        // Wherever the person moved it, and with the fields the Dock adds.
        var moved = others
        var adopted = AppsMenuDockTile.tile(helperURL: helper)
        adopted["GUID"] = 99
        moved.insert(adopted, at: 2)
        #expect(AppsMenuDockTile.adding(helperURL: helper, to: moved) == nil)
    }

    @Test func theDocksTrailingSlashStillCountsAsTheSameApp() throws {
        var entry = AppsMenuDockTile.tile(helperURL: URL(filePath: "/Applications/Simpler Mac.app/Contents/Helpers/Apps Menu.app"))
        var data = entry["tile-data"] as! [String: Any]
        data["file-data"] = ["_CFURLString": "file:///Applications/Simpler%20Mac.app/Contents/Helpers/Apps%20Menu.app/", "_CFURLStringType": 15]
        entry["tile-data"] = data
        #expect(AppsMenuDockTile.adding(helperURL: helper, to: [entry] + others) == nil)
    }

    @Test func aTileForAnotherCopyIsReplacedInItsPlace() throws {
        let old = AppsMenuDockTile.tile(helperURL: URL(filePath: "/Users/someone/Downloads/Simpler Mac.app/Contents/Helpers/Apps Menu.app", directoryHint: .isDirectory))
        let list: [Any] = [dockEntry("Writer", guid: 1), old, dockEntry("Mailer", guid: 2)]
        let changed = try #require(AppsMenuDockTile.adding(helperURL: helper, to: list))
        #expect(changed.count == 3)
        #expect(same([changed[0], changed[2]], [list[0], list[2]]))
        #expect(AppsMenuDockTile.address(of: changed[1]) == helper.absoluteString)
    }

    @Test func removingTakesOnlyItsOwnTile() throws {
        let with = try #require(AppsMenuDockTile.adding(helperURL: helper, to: others))
        let removed = try #require(AppsMenuDockTile.removing(from: with))
        #expect(same(removed, others))
        #expect(AppsMenuDockTile.removing(from: others) == nil)
        #expect(AppsMenuDockTile.removing(from: []) == nil)
    }

    @Test func aTileIsKnownByItsPlaceInsideSimplerMacEvenWithoutItsBundleID() {
        let byPath: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": ["file-data": ["_CFURLString": "file:///Applications/Simpler%20Mac.app/Contents/Helpers/Apps%20Menu.app/"]],
        ]
        #expect(AppsMenuDockTile.isAppsMenuTile(byPath))
        #expect(!AppsMenuDockTile.isAppsMenuTile(dockEntry("Writer", guid: 1)))
        #expect(!AppsMenuDockTile.isAppsMenuTile("not a tile"))
        // An app of the same name elsewhere is not it.
        let lookalike: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": ["file-data": ["_CFURLString": "file:///Applications/Apps%20Menu.app/"]],
        ]
        #expect(!AppsMenuDockTile.isAppsMenuTile(lookalike))
    }

    @MainActor
    @Test func theSetupWritesOnlyWhenSomethingChanges() {
        let store = FakeDockAppsStore(others)
        let setup = AppsMenuDockSetup(store: store)
        #expect(!setup.isInDock())
        #expect(setup.add(helperURL: helper))
        #expect(store.writes == 1)
        #expect(setup.isInDock())
        #expect(!setup.add(helperURL: helper))
        #expect(store.writes == 1)
        #expect(setup.remove())
        #expect(store.writes == 2)
        #expect(same(store.apps!, others))
        #expect(!setup.remove())
        #expect(store.writes == 2)
    }

    @MainActor
    @Test func anUnreadableDockIsNeitherWrittenNorTakenAsTheIconGone() {
        let store = FakeDockAppsStore(nil)
        let setup = AppsMenuDockSetup(store: store)
        #expect(!setup.add(helperURL: helper))
        #expect(!setup.remove())
        #expect(store.writes == 0)
        #expect(setup.isInDock())
    }

    @Test func theSwitchHandsBackOnlyAfterTheIconIsMissingTwiceInARow() {
        var watch = AppsMenuDockWatch()
        let results = [false, true, false, false].map { watch.record(isInDock: $0) }
        #expect(results == [false, false, false, true])
    }

    @Test func aHelperOfAnotherBuildQuits() {
        let info: [String: Any] = ["CFBundleVersion": "42", "SimplerMacGitCommit": "abc1234"]
        let own = AppsMenuHelperBuild.identity(info: info)
        #expect(own == "42 abc1234")
        #expect(AppsMenuHelperBuild.identity(info: nil) == "unknown unknown")
        #expect(!AppsMenuHelperBuild.shouldQuit(own: own, current: "42 abc1234"))
        #expect(AppsMenuHelperBuild.shouldQuit(own: own, current: "43 def5678"))
        // An empty build asks every helper to quit, as turning the switch off does.
        #expect(AppsMenuHelperBuild.shouldQuit(own: own, current: ""))
    }
}

@Suite struct AppsMenuPanelGeometryTests {
    /// The probe's screen: 2560 by 1440 points, the Dock at the bottom 89 points tall, a menu
    /// bar of 33.
    private let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let visibleAboveDock = CGRect(x: 0, y: 89, width: 2560, height: 1440 - 89 - 33)
    private let size = CGSize(width: 376, height: 300)

    @Test func theDocksEdgeComesFromItsPreference() {
        #expect(DockEdge(orientation: nil) == .bottom)
        #expect(DockEdge(orientation: "left") == .left)
        #expect(DockEdge(orientation: "right") == .right)
        #expect(DockEdge(orientation: "bottom") == .bottom)
        #expect(DockEdge(orientation: "sideways") == .bottom)
        #expect(DockEdge(orientation: 3) == .bottom)
    }

    @Test func withTheDockAtTheBottomThePanelSitsAboveTheIconClearOfItsName() {
        // The pointer as the probe saw it on a kept icon.
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 346, y: 46), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(frame.midX == 346)
        #expect(frame.minY == CGFloat(89 + 30))
        #expect(frame.size == size)
    }

    @Test func nearTheScreensSideThePanelStaysOnScreen() {
        let left = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 40, y: 46), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(left.minX == 8)
        let right = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 2550, y: 46), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(right.maxX == CGFloat(2560 - 8))
    }

    @Test func withTheDockAtTheLeftThePanelSitsBesideIt() {
        let visible = CGRect(x: 89, y: 0, width: 2560 - 89, height: 1440 - 33)
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 44, y: 700), screenFrame: screen, visibleFrame: visible, dockEdge: .left)
        #expect(frame.minX == CGFloat(89 + 30))
        #expect(frame.midY == 700)
    }

    @Test func withTheDockAtTheRightThePanelSitsBesideIt() {
        let visible = CGRect(x: 0, y: 0, width: 2560 - 89, height: 1440 - 33)
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 2516, y: 1380), screenFrame: screen, visibleFrame: visible, dockEdge: .right)
        #expect(frame.maxX == CGFloat(2560 - 89 - 30))
        // Near the top, it stays under the menu bar.
        #expect(frame.maxY == CGFloat(1440 - 33 - 8))
    }

    @Test func aHiddenDockIsGivenRoomAsIfItShowed() {
        let visible = CGRect(x: 0, y: 4, width: 2560, height: 1440 - 4 - 33)
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 1000, y: 40), screenFrame: screen, visibleFrame: visible, dockEdge: .bottom)
        #expect(frame.minY == CGFloat(80 + 30))
    }

    @Test func farFromTheDockThePanelOpensInTheMiddleOfTheScreen() {
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 400, y: 900), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(frame.midX == visibleAboveDock.midX)
        #expect(frame.midY == visibleAboveDock.midY)
        // A pointer over the left edge does not count when the Dock is at the bottom.
        let side = AppsMenuPlacement.frame(
            panelSize: size, pointer: CGPoint(x: 10, y: 900), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(side.midX == visibleAboveDock.midX)
    }

    @Test func aPointerOnAnotherScreenCountsAsFarFromTheDock() {
        #expect(!AppsMenuPlacement.isNearDock(
            pointer: CGPoint(x: 3000, y: 10), edge: .bottom, thickness: 89, screenFrame: screen))
        #expect(AppsMenuPlacement.isNearDock(pointer: CGPoint(x: 300, y: 89 + 24), edge: .bottom, thickness: 89, screenFrame: screen))
        #expect(!AppsMenuPlacement.isNearDock(pointer: CGPoint(x: 300, y: 89 + 25), edge: .bottom, thickness: 89, screenFrame: screen))
    }

    @Test func aPanelTallerThanTheRoomKeepsItsTopEdgeInReach() {
        let tall = CGSize(width: 376, height: 2000)
        let frame = AppsMenuPlacement.frame(
            panelSize: tall, pointer: CGPoint(x: 346, y: 46), screenFrame: screen, visibleFrame: visibleAboveDock,
            dockEdge: .bottom)
        #expect(frame.minY == CGFloat(89 + 8))
    }

    @Test func thePanelSizeHoldsEveryThingUpToAFewRows() {
        let one = AppsMenuPanelSize.size(count: 1, layout: .grid)
        let four = AppsMenuPanelSize.size(count: 4, layout: .grid)
        let five = AppsMenuPanelSize.size(count: 5, layout: .grid)
        #expect(one == four)
        #expect(five.height == four.height + AppsMenuPanelSize.gridTile.height)
        #expect(four.width == CGFloat(112 * 4 + 24))
        #expect(AppsMenuPanelSize.size(count: 20, layout: .grid) == AppsMenuPanelSize.size(count: 40, layout: .grid))
        // A quarter larger than the first version's 56-point icons and 376-point panel.
        #expect(AppsMenuPanelSize.gridIcon >= 56 * 1.25)
        #expect(four.width >= 376 * 1.25)
        // "Google Chrome" measures 88.15 points in the 12-point system font on macOS 27.
        #expect(AppsMenuPanelSize.gridLabelWidth >= 89)
        #expect(AppsMenuPanelSize.size(count: 3, layout: .list).height == CGFloat(12 + 40 + 34 * 3 + 12))
        #expect(AppsMenuPanelSize.size(count: 12, layout: .list) == AppsMenuPanelSize.size(count: 30, layout: .list))
        #expect(AppsMenuPanelSize.size(count: 0, layout: .grid) == AppsMenuPanelSize.empty)
        #expect(AppsMenuPanelSize.size(count: 0, layout: .list) == AppsMenuPanelSize.empty)
    }

    @Test func aSecondClickOnTheDockIconClosesThePanel() {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(AppsMenuDockClick.action(isOpen: true, closedForClickOutsideAt: nil, now: now) == .close)
        #expect(AppsMenuDockClick.action(isOpen: false, closedForClickOutsideAt: nil, now: now) == .open)
        // The same click closed it a moment ago as a click outside: it stays closed.
        #expect(AppsMenuDockClick.action(isOpen: false, closedForClickOutsideAt: now.addingTimeInterval(-0.1), now: now)
            == .closedByThisClick)
        // A later click opens it again.
        #expect(AppsMenuDockClick.action(isOpen: false, closedForClickOutsideAt: now.addingTimeInterval(-2), now: now) == .open)
    }
}

@Suite struct SiteIconLinksTests {
    private let page = URL(string: "https://example.com/bank/home")!

    @Test func withoutHTMLTheConventionalPlacesAreTried() {
        #expect(SiteIconLinks.candidates(html: nil, pageURL: page).map(\.absoluteString) == [
            "https://example.com/apple-touch-icon.png", "https://example.com/favicon.ico",
        ])
    }

    @Test func applesPictureComesFirstThenTheLargestIcon() {
        let html = """
            <html><head>
            <link rel="icon" href="/small.png" sizes="16x16">
            <LINK REL='icon' HREF='big.png' SIZES='32x32 192x192'>
            <link rel=stylesheet href=/style.css>
            <link href="https://cdn.example.com/touch.png" rel="apple-touch-icon">
            <link rel="shortcut icon" href="/favicon.ico">
            </head></html>
            """
        #expect(SiteIconLinks.candidates(html: html, pageURL: page).map(\.absoluteString) == [
            "https://cdn.example.com/touch.png",
            "https://example.com/bank/big.png",
            "https://example.com/small.png",
            "https://example.com/favicon.ico",
            "https://example.com/apple-touch-icon.png",
        ])
    }

    @Test func linksThatAreNotPicturesOrNotOnTheWebAreSkipped() {
        let html = """
            <link rel="icon" href="data:image/png;base64,AAAA">
            <link rel="icon" href="">
            <linked rel="icon" href="/nope.png">
            <link rel="preload" href="/font.woff2">
            """
        #expect(SiteIconLinks.candidates(html: html, pageURL: page).map(\.absoluteString) == [
            "https://example.com/apple-touch-icon.png", "https://example.com/favicon.ico",
        ])
    }

    @Test func sizesAreReadAsTheirLargerSide() {
        #expect(SiteIconLinks.largestSize(nil) == 0)
        #expect(SiteIconLinks.largestSize("16x16 180x180") == 180)
        #expect(SiteIconLinks.largestSize("any") == Int.max)
        #expect(SiteIconLinks.largestSize("junk") == 0)
    }

    @Test func entitiesInAnAddressAreDecoded() {
        let html = #"<link rel="icon" href="/icon.png?a=1&amp;b=2">"#
        #expect(SiteIconLinks.candidates(html: html, pageURL: page).first?.absoluteString == "https://example.com/icon.png?a=1&b=2")
    }
}

@Suite struct AppsMenuPanelFocusTests {
    /// The second click on the Dock icon closes the panel as a click outside, then the Dock
    /// makes the Apps Menu active. The focus goes back to the app that was in front.
    @Test func closingWithoutOpeningGivesTheFocusBackWhileTheAppsMenuIsActive() {
        #expect(AppsMenuPanelClose.dismissed.givesFocusBack(isActive: true, isPanelOpen: false))
        #expect(AppsMenuPanelClose.clickOutside.givesFocusBack(isActive: true, isPanelOpen: false))
    }

    @Test func openingAThingLeavesTheFocusToIt() {
        #expect(!AppsMenuPanelClose.opened.givesFocusBack(isActive: true, isPanelOpen: false))
    }

    /// A click on another app gave that app the focus already, and a panel open again since
    /// keeps it.
    @Test func nothingToGiveBackWhenAnotherAppIsActiveOrThePanelIsOpenAgain() {
        #expect(!AppsMenuPanelClose.clickOutside.givesFocusBack(isActive: false, isPanelOpen: false))
        #expect(!AppsMenuPanelClose.dismissed.givesFocusBack(isActive: false, isPanelOpen: false))
        #expect(!AppsMenuPanelClose.clickOutside.givesFocusBack(isActive: true, isPanelOpen: true))
    }
}

@Suite struct AppsMenuPanelKeyTests {
    private func action(
        _ keyCode: UInt16, _ characters: String? = nil, modifiers: Bool = false, composing: Bool = false,
        focused: Bool = false, empty: Bool = true
    ) -> AppsMenuPanelKey.Action {
        AppsMenuPanelKey.action(
            keyCode: keyCode, characters: characters, hasCommandOrControl: modifiers, isComposing: composing,
            searchFieldFocused: focused, searchTextIsEmpty: empty)
    }

    @Test func escapeClosesThePanelFromEveryState() {
        #expect(action(53, "\u{1b}") == .close)
        #expect(action(53, "\u{1b}", focused: true) == .close)
        #expect(action(53, "\u{1b}", focused: true, empty: false) == .close)
    }

    @Test func escapeIsLeftToAnInputMethodComposingText() {
        #expect(action(53, "\u{1b}", composing: true, focused: true, empty: false) == .pass)
    }

    @Test func shortcutsAreLeftToTheWindow() {
        #expect(action(53, "\u{1b}", modifiers: true) == .pass)
        #expect(action(0, "a", modifiers: true) == .pass)
    }

    @Test func returnAndEnterOpenTheHighlightedThing() {
        #expect(action(36, "\r") == .openHighlighted)
        #expect(action(76, "\u{3}") == .openHighlighted)
        #expect(action(36, "\r", focused: true, empty: false) == .openHighlighted)
    }

    @Test func theArrowsMoveTheHighlight() {
        #expect(action(123) == .move(.left))
        #expect(action(124) == .move(.right))
        #expect(action(125) == .move(.down))
        #expect(action(126) == .move(.up))
        // In the search field with nothing typed, all four still move it.
        #expect(action(123, focused: true) == .move(.left))
    }

    @Test func whileTextIsTypedLeftAndRightBelongToTheTextAndUpAndDownStillMove() {
        #expect(action(123, focused: true, empty: false) == .pass)
        #expect(action(124, focused: true, empty: false) == .pass)
        #expect(action(125, focused: true, empty: false) == .move(.down))
        #expect(action(126, focused: true, empty: false) == .move(.up))
    }

    @Test func typingALetterStartsASearch() {
        #expect(action(11, "b") == .startSearch)
        #expect(action(11, "B") == .startSearch)
        #expect(action(49, " ") == .startSearch)
        // Once the field has the focus, the letters are its own.
        #expect(action(11, "b", focused: true) == .pass)
    }

    @Test func otherKeysAreLeftAlone() {
        #expect(action(48, "\t") == .pass)
        #expect(action(51, "\u{7f}") == .pass)
        #expect(action(122, "\u{f704}") == .pass)
    }

    @Test func typedTextIsTold() {
        #expect(AppsMenuPanelKey.isTypedText("a"))
        #expect(AppsMenuPanelKey.isTypedText("é"))
        #expect(!AppsMenuPanelKey.isTypedText(nil))
        #expect(!AppsMenuPanelKey.isTypedText(""))
        #expect(!AppsMenuPanelKey.isTypedText("\r"))
        #expect(!AppsMenuPanelKey.isTypedText("\u{7f}"))
        #expect(!AppsMenuPanelKey.isTypedText("\u{f700}"))
    }
}

@Suite struct AppsMenuHighlightTests {
    private func move(_ from: Int?, _ arrow: AppsMenuArrow, count: Int = 10, _ layout: AppsMenuLayout = .grid) -> Int? {
        AppsMenuHighlight.moved(from: from, arrow: arrow, count: count, layout: layout)
    }

    @Test func theFirstPressHighlightsTheFirstThingWhicheverArrow() {
        for arrow in AppsMenuArrow.allCases {
            #expect(move(nil, arrow) == 0)
            #expect(move(nil, arrow, .list) == 0)
        }
        #expect(move(nil, .down, count: 0) == nil)
        // A highlight left past the end of a shorter list of matches starts over.
        #expect(move(12, .right) == 0)
    }

    /// Ten things in four columns: rows 0-3, 4-7, 8-9.
    @Test func inTheGridLeftAndRightFollowTheOrderAcrossRows() {
        #expect(move(1, .right) == 2)
        #expect(move(3, .right) == 4)
        #expect(move(4, .left) == 3)
        #expect(move(0, .left) == 0)
        #expect(move(9, .right) == 9)
    }

    @Test func inTheGridUpAndDownMoveARow() {
        #expect(move(1, .down) == 5)
        #expect(move(5, .down) == 9)
        #expect(move(5, .up) == 1)
        #expect(move(2, .up) == 2)
        // Nothing straight below 6 and 7: the last thing, on the row below.
        #expect(move(6, .down) == 9)
        #expect(move(7, .down) == 9)
        // On the last row, down stays.
        #expect(move(8, .down) == 8)
        #expect(move(9, .down) == 9)
    }

    @Test func aGridOfOneRowKeepsUpAndDownInPlace() {
        #expect(move(2, .down, count: 3) == 2)
        #expect(move(2, .up, count: 3) == 2)
    }

    @Test func inTheListOnlyUpAndDownMove() {
        #expect(move(0, .down, .list) == 1)
        #expect(move(1, .up, .list) == 0)
        #expect(move(0, .up, .list) == 0)
        #expect(move(9, .down, .list) == 9)
        #expect(move(4, .left, .list) == 4)
        #expect(move(4, .right, .list) == 4)
    }

    /// Typing "ba" in a grid leaves two matches on one row. Up and down still step between
    /// them, since left and right belong to the text.
    @Test func whileTypingUpAndDownStepThroughTheMatchesInOrder() {
        #expect(AppsMenuHighlight.arrowLayout(panel: .grid, typingInSearch: true) == .list)
        #expect(AppsMenuHighlight.arrowLayout(panel: .grid, typingInSearch: false) == .grid)
        #expect(AppsMenuHighlight.arrowLayout(panel: .list, typingInSearch: true) == .list)
        let layout = AppsMenuHighlight.arrowLayout(panel: .grid, typingInSearch: true)
        #expect(AppsMenuHighlight.moved(from: 0, arrow: .down, count: 2, layout: layout) == 1)
        #expect(AppsMenuHighlight.moved(from: 1, arrow: .up, count: 2, layout: layout) == 0)
    }

    @Test func aSearchHighlightsItsFirstMatch() {
        #expect(AppsMenuHighlight.afterSearch(query: "ba", matchCount: 3) == 0)
        #expect(AppsMenuHighlight.afterSearch(query: "zoom", matchCount: 0) == nil)
        #expect(AppsMenuHighlight.afterSearch(query: "", matchCount: 10) == nil)
        #expect(AppsMenuHighlight.afterSearch(query: "  ", matchCount: 10) == nil)
    }
}
