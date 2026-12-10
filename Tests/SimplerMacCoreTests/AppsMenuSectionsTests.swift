import CoreGraphics
import Foundation
import Testing
@testable import SimplerMacCore

private func app(_ name: String, _ section: String? = nil, id: Int) -> AppsMenuThing {
    AppsMenuThing(
        id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", id))!, name: name,
        kind: .app(.init(path: "/System/Applications/\(name).app", bundleIdentifier: "com.example.\(name.lowercased())")),
        section: section)
}

@Suite struct AppsMenuSectionsFileTests {
    @Test func sectionsRoundTripThroughTheFile() throws {
        let contents = AppsMenuContents(
            layout: .list, sections: ["Everyday", "On the web"],
            things: [app("Mail", id: 1), app("Notes", "Everyday", id: 2), app("Bank", "On the web", id: 3)])
        let data = try contents.encoded()
        #expect(AppsMenuContents.decoded(from: data) == contents)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"sections\" : ["))
        #expect(text.contains("\"section\" : \"Everyday\""))
        // A thing in no section writes no section key, as 0.8.0 did.
        #expect(text.components(separatedBy: "\"section\" :").count == 3)
    }

    /// A file as 0.8.0 wrote it: no sections, and a settings page by its short name.
    @Test func aFileFromTheFirstVersionStillReads() {
        let json = """
            {"version": 1, "layout": "grid", "things": [
              {"id": "00000000-0000-0000-0000-000000000001", "name": "Mail", "kind": "app",
               "app": {"path": "/System/Applications/Mail.app", "bundleIdentifier": "com.apple.mail"}},
              {"id": "00000000-0000-0000-0000-000000000003", "name": "Wi-Fi", "kind": "settingsPage",
               "settingsPage": "wifi"}
            ]}
            """
        let contents = AppsMenuContents.decoded(from: Data(json.utf8))
        #expect(contents.sections.isEmpty)
        #expect(contents.things.count == 2)
        #expect(contents.things.allSatisfy { $0.section == nil })
        #expect(contents.things[1].kind == .settingsPage(SettingsPage(.wifi)))
        #expect(contents.things[1].kind == .settingsPage(SettingsPage(extensionID: "com.apple.wifi-settings-extension")))
    }

    /// A known page is written by its short name, so 0.8.0 reads it; any other by its ID.
    @Test func settingsPagesAreWrittenSoTheFirstVersionReadsTheOnesItKnows() throws {
        let known = AppsMenuThing(name: "Wi-Fi", kind: .settingsPage(SettingsPage(.wifi)))
        let other = AppsMenuThing(name: "Lock Screen", kind: .settingsPage(SettingsPage(extensionID: "com.apple.Lock-Screen-Settings.extension")))
        let contents = AppsMenuContents(things: [known, other])
        let text = String(decoding: try contents.encoded(), as: UTF8.self)
        #expect(text.contains("\"settingsPage\" : \"wifi\""))
        #expect(text.contains("\"settingsPage\" : \"com.apple.Lock-Screen-Settings.extension\""))
        #expect(AppsMenuContents.decoded(from: try contents.encoded()) == contents)
    }

    @Test func aSectionOrPageThatCannotBeReadDoesNotLoseTheRest() {
        let json = """
            {"layout": "grid", "sections": 7, "things": [
              {"id": "00000000-0000-0000-0000-000000000001", "name": "Mail", "kind": "app", "section": 12,
               "app": {"path": "/System/Applications/Mail.app"}},
              {"id": "00000000-0000-0000-0000-000000000002", "name": "Notes", "kind": "app", "section": "  Everyday ",
               "app": {"path": "/System/Applications/Notes.app"}},
              {"id": "00000000-0000-0000-0000-000000000003", "name": "Odd", "kind": "settingsPage",
               "settingsPage": "not a page"}
            ]}
            """
        let contents = AppsMenuContents.decoded(from: Data(json.utf8))
        #expect(contents.things.map(\.name) == ["Mail", "Notes"])
        #expect(contents.things[0].section == nil)
        #expect(contents.things[1].section == "Everyday")
        // The list of sections could not be read, so it is rebuilt from the things.
        #expect(contents.sections == ["Everyday"])
    }

    @Test func theSectionListKeepsOnlySectionsInUseOnceEach() {
        let contents = AppsMenuContents(
            sections: ["Gone", "B", "A", "B"], things: [app("x", "A", id: 1), app("y", "B", id: 2), app("z", "C", id: 3)])
        #expect(contents.sections == ["B", "A", "C"])
    }
}

@Suite struct AppsMenuSectionsChangeTests {
    private var sample: AppsMenuContents {
        AppsMenuContents(
            sections: ["Everyday", "On the web"],
            things: [app("Mail", "Everyday", id: 1), app("Calculator", id: 2), app("Bank", "On the web", id: 3),
                     app("Notes", "Everyday", id: 4)])
    }

    @Test func thingsWithNoSectionComeFirstThenEachSectionInTheOrderMade() {
        let groups = AppsMenuSections.groups(sample)
        #expect(groups.map(\.title) == [nil, "Everyday", "On the web"])
        #expect(groups.map { $0.things.map(\.name) } == [["Calculator"], ["Mail", "Notes"], ["Bank"]])
        #expect(AppsMenuSections.displayOrder(sample).map(\.name) == ["Calculator", "Mail", "Notes", "Bank"])
    }

    @Test func aMenuWithNoSectionsIsOneRunWithNoHeading() {
        let contents = AppsMenuContents(things: [app("Mail", id: 1), app("Notes", id: 2)])
        #expect(AppsMenuSections.groups(contents) == [AppsMenuSections.Group(title: nil, things: contents.things)])
        #expect(AppsMenuSections.groups(.empty).isEmpty)
    }

    @Test func movingToANewSectionMakesItLast() {
        var contents = sample
        contents.move(contents.things[1].id, toSection: "  Tools ")
        #expect(contents.sections == ["Everyday", "On the web", "Tools"])
        #expect(contents.things[1].section == "Tools")
    }

    @Test func aNameThatIsThereAlreadyMeansThatSectionIgnoringCase() {
        var contents = sample
        contents.move(contents.things[1].id, toSection: "everyday")
        #expect(contents.sections == ["Everyday", "On the web"])
        #expect(contents.things[1].section == "Everyday")
    }

    @Test func anEmptiedSectionGoesAway() {
        var contents = sample
        contents.move(contents.things[2].id, toSection: nil)
        #expect(contents.sections == ["Everyday"])
        #expect(contents.things[2].section == nil)
        // A blank name is no section.
        contents.move(contents.things[0].id, toSection: "   ")
        #expect(contents.things[0].section == nil)
        contents.remove(contents.things[3].id)
        #expect(contents.sections.isEmpty)
    }

    @Test func renamingKeepsTheSectionsPlace() {
        var contents = sample
        contents.renameSection("Everyday", to: "Every day")
        #expect(contents.sections == ["Every day", "On the web"])
        #expect(contents.things.filter { $0.section == "Every day" }.map(\.name) == ["Mail", "Notes"])
        contents.renameSection("Every day", to: "  ")
        #expect(contents.sections == ["Every day", "On the web"])
    }

    @Test func renamingToAnotherSectionsNameJoinsThem() {
        var contents = sample
        contents.renameSection("On the web", to: "EVERYDAY")
        #expect(contents.sections == ["Everyday"])
        #expect(contents.things.compactMap(\.section) == ["Everyday", "Everyday", "Everyday"])
    }

    @Test func removingASectionKeepsItsThings() {
        var contents = sample
        contents.removeSection("Everyday")
        #expect(contents.things.count == 4)
        #expect(contents.sections == ["On the web"])
        #expect(AppsMenuSections.groups(contents).first?.things.map(\.name) == ["Mail", "Calculator", "Notes"])
    }

    @Test func changingAThingKeepsItsSection() {
        var contents = sample
        var changed = contents.things[0]
        changed.name = "Post"
        changed.section = nil
        contents.replace(changed)
        #expect(contents.things[0].name == "Post")
        #expect(contents.things[0].section == "Everyday")
    }

    @Test func newThingsGoAtTheEndInNoSection() {
        var contents = sample
        contents.add([app("Maps", id: 9)])
        #expect(contents.things.last?.name == "Maps")
        #expect(AppsMenuSections.groups(contents).first?.things.map(\.name) == ["Calculator", "Maps"])
    }

    @Test func aSearchShowsItsMatchesAsOneRunWithNoHeadings() {
        let shown = AppsMenuSections.shown(sample, query: "a")
        #expect(shown.count == 1)
        #expect(shown[0].title == nil)
        // In the order the panel shows things, not the order they were added.
        #expect(shown[0].things.map(\.name) == ["Calculator", "Mail", "Bank"])
        #expect(AppsMenuSections.shown(sample, query: "zoom").isEmpty)
        #expect(AppsMenuSections.shown(sample, query: " ").map(\.title) == [nil, "Everyday", "On the web"])
    }

    @Test func whatIsInTheMenuAlready() {
        let contents = AppsMenuContents(things: [
            app("Mail", id: 1),
            AppsMenuThing(name: "Wi-Fi", kind: .settingsPage(SettingsPage(.wifi))),
        ])
        #expect(contents.containsApp(path: "/System/Applications/Mail.app", bundleIdentifier: nil))
        #expect(contents.containsApp(path: "/System/Applications/Mail.app/", bundleIdentifier: nil))
        #expect(contents.containsApp(path: "/Applications/Elsewhere/Mail.app", bundleIdentifier: "com.example.mail"))
        #expect(!contents.containsApp(path: "/System/Applications/Notes.app", bundleIdentifier: "com.apple.Notes"))
        #expect(contents.containsSettingsPage("com.apple.wifi-settings-extension"))
        #expect(!contents.containsSettingsPage("com.apple.Sound-Settings.extension"))
    }
}

@Suite struct AppsMenuArrowsAcrossSectionsTests {
    /// Sections of 6, 2 and 2 in the grid: rows 0-3, 4-5, 6-7, 8-9.
    private let groups = [6, 2, 2]

    private func move(_ from: Int?, _ arrow: AppsMenuArrow, _ layout: AppsMenuLayout = .grid) -> Int? {
        AppsMenuHighlight.moved(from: from, arrow: arrow, groupSizes: groups, layout: layout)
    }

    @Test func eachSectionStartsANewRow() {
        #expect(AppsMenuHighlight.gridRows(groupSizes: groups) == [0..<4, 4..<6, 6..<8, 8..<10])
        #expect(AppsMenuHighlight.gridRows(groupSizes: [0, 3]) == [0..<3])
        #expect(AppsMenuHighlight.gridRows(groupSizes: []).isEmpty)
    }

    @Test func leftAndRightRunAcrossSectionsAsOneRun() {
        #expect(move(5, .right) == 6)
        #expect(move(6, .left) == 5)
        #expect(move(9, .right) == 9)
    }

    /// Up and down keep the column, and go to the end of a shorter row.
    @Test func upAndDownMoveARowAcrossAHeading() {
        #expect(move(0, .down) == 4)
        #expect(move(3, .down) == 5)
        #expect(move(5, .down) == 7)
        #expect(move(4, .down) == 6)
        #expect(move(7, .down) == 9)
        #expect(move(9, .up) == 7)
        #expect(move(6, .up) == 4)
        #expect(move(5, .up) == 1)
        #expect(move(1, .up) == 1)
        #expect(move(8, .down) == 8)
    }

    @Test func inTheListTheSectionsAreOneRun() {
        #expect(move(5, .down, .list) == 6)
        #expect(move(6, .up, .list) == 5)
        #expect(move(nil, .down, .list) == 0)
    }

    @Test func thePanelMakesRoomForHeadings() {
        let none = AppsMenuPanelSize.size(groupSizes: [4], headings: 0, layout: .grid)
        let two = AppsMenuPanelSize.size(groupSizes: [2, 2], headings: 2, layout: .grid)
        #expect(two.height == none.height + AppsMenuPanelSize.gridTile.height + 2 * AppsMenuPanelSize.headingHeight)
        let list = AppsMenuPanelSize.size(groupSizes: [2, 2], headings: 1, layout: .list)
        #expect(list.height == AppsMenuPanelSize.size(count: 4, layout: .list).height + AppsMenuPanelSize.headingHeight)
        // Still a few rows' worth, then it scrolls.
        let many = AppsMenuPanelSize.size(groupSizes: [8, 8, 8], headings: 3, layout: .grid)
        #expect(many == AppsMenuPanelSize.size(count: 40, layout: .grid))
        let contents = AppsMenuContents(things: [app("Mail", "A", id: 1), app("Notes", id: 2)])
        #expect(AppsMenuPanelSize.size(for: contents) == AppsMenuPanelSize.size(groupSizes: [1, 1], headings: 1, layout: .grid))
        #expect(AppsMenuPanelSize.size(for: .empty) == AppsMenuPanelSize.empty)
    }
}

@Suite struct AppsMenuIndexTests {
    @Test func theAppFoldersAreTheMacsAndThePersons() {
        #expect(AppsMenuAppIndex.folders(home: "/Users/someone") == [
            "/Applications", "/System/Applications", "/Users/someone/Applications",
        ])
    }

    @Test func appsAndFoldersToLookInto() {
        #expect(AppsMenuAppIndex.isApp(fileName: "Mail.app"))
        #expect(AppsMenuAppIndex.isApp(fileName: "Odd.APP"))
        #expect(!AppsMenuAppIndex.isApp(fileName: ".Hidden.app"))
        #expect(!AppsMenuAppIndex.isApp(fileName: "Readme.txt"))
        #expect(AppsMenuAppIndex.isFolderToSearch(fileName: "Utilities", isDirectory: true, isPackage: false))
        #expect(!AppsMenuAppIndex.isFolderToSearch(fileName: "Mail.app", isDirectory: true, isPackage: true))
        #expect(!AppsMenuAppIndex.isFolderToSearch(fileName: "Bundle.plugin", isDirectory: true, isPackage: true))
        #expect(!AppsMenuAppIndex.isFolderToSearch(fileName: ".git", isDirectory: true, isPackage: false))
        #expect(!AppsMenuAppIndex.isFolderToSearch(fileName: "file", isDirectory: false, isPackage: false))
    }

    @Test func eachAppIsListedOnceSortedByName() {
        let found = [
            IndexedApp(name: "notes", path: "/Applications/Notes.app", bundleIdentifier: "com.apple.Notes"),
            IndexedApp(name: "Notes copy", path: "/Users/someone/Applications/Notes.app", bundleIdentifier: "com.apple.notes"),
            IndexedApp(name: "App 10", path: "/Applications/App 10.app", bundleIdentifier: nil),
            IndexedApp(name: "App 9", path: "/Applications/App 9.app", bundleIdentifier: nil),
            IndexedApp(name: "  ", path: "/Applications/Blank.app", bundleIdentifier: "x"),
            IndexedApp(name: "App 9", path: "/Applications/App 9.app", bundleIdentifier: nil),
        ]
        #expect(AppsMenuAppIndex.listed(found).map(\.name) == ["App 9", "App 10", "notes"])
    }

    private func info(_ id: String, allows: Any? = true, point: String = SettingsPageIndex.extensionPoint,
                      display: String? = nil) -> [String: Any] {
        var settings: [String: Any] = [:]
        if let allows { settings["allowsXAppleSystemPreferencesURLScheme"] = allows }
        var info: [String: Any] = [
            "CFBundleIdentifier": id,
            "EXAppExtensionAttributes": ["EXExtensionPointIdentifier": point, "SettingsExtensionAttributes": settings] as [String: Any],
        ]
        if let display { info["CFBundleDisplayName"] = display }
        return info
    }

    @Test func aPageIsListedWhenItSaysItOpensFromTheAddress() {
        let page = SettingsPageIndex.page(info: info("com.apple.Lock-Screen-Settings.extension"), localizedName: "Lock Screen")
        #expect(page == IndexedSettingsPage(extensionID: "com.apple.Lock-Screen-Settings.extension", name: "Lock Screen"))
        #expect(page?.page.address?.absoluteString == "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")
    }

    @Test func aPageThatDoesNotOpenFromTheAddressOrIsNotAPageIsLeftOut() {
        #expect(SettingsPageIndex.page(info: info("a.b", allows: nil), localizedName: "Home") == nil)
        #expect(SettingsPageIndex.page(info: info("a.b", allows: false), localizedName: "Home") == nil)
        #expect(SettingsPageIndex.page(info: info("a.b", point: "com.apple.other"), localizedName: "X") == nil)
        #expect(SettingsPageIndex.page(info: ["CFBundleIdentifier": "a.b"], localizedName: "X") == nil)
        #expect(SettingsPageIndex.page(
            info: info("com.apple.Profiles-Settings.extension"), localizedName: "Device Management") == nil)
    }

    @Test func thePagesNameIsTheSystemsThenTheTablesThenItsOwnIfReadable() {
        // The system's own name, in the person's language.
        #expect(SettingsPageIndex.page(info: info("com.apple.wifi-settings-extension"), localizedName: "Wi‑Fi")?.name == "Wi‑Fi")
        // No name in the person's language: the known table.
        #expect(SettingsPageIndex.page(
            info: info("com.apple.Battery-Settings.extension", display: "PowerPreferences"), localizedName: nil)?.name == "Battery")
        // The fallback table.
        #expect(SettingsPageIndex.page(
            info: info("com.apple.HeadphoneSettings", display: "HeadphoneSettingsExtension"), localizedName: nil)?.name
            == "Headphones")
        // Its own display name, when it is one for people.
        #expect(SettingsPageIndex.page(info: info("a.b", display: "Startup Disk"), localizedName: nil)?.name == "Startup Disk")
        // A program's name is no name at all.
        #expect(SettingsPageIndex.page(info: info("a.b", display: "LoginItems"), localizedName: nil) == nil)
    }

    @Test func programNamesAreTold() {
        #expect(SettingsPageIndex.looksInternal("PowerPreferences"))
        #expect(SettingsPageIndex.looksInternal("HeadphoneSettingsExtension"))
        #expect(SettingsPageIndex.looksInternal("DisplaysExt"))
        #expect(!SettingsPageIndex.looksInternal("VPN"))
        #expect(!SettingsPageIndex.looksInternal("Bluetooth"))
        #expect(!SettingsPageIndex.looksInternal("AirDrop & Continuity"))
    }

    @Test func thePagesAreSortedAndTheKnownOnesStandInWhenNoneAreFound() {
        let listed = SettingsPageIndex.listed([
            IndexedSettingsPage(extensionID: "b", name: "Sound"), IndexedSettingsPage(extensionID: "a", name: "Appearance"),
            IndexedSettingsPage(extensionID: "b", name: "Sound"),
        ])
        #expect(listed.map(\.name) == ["Appearance", "Sound"])
        #expect(SettingsPageIndex.listed([]).count == SystemSettingsPage.allCases.count)
        #expect(IndexedSettingsPage(extensionID: SystemSettingsPage.printersAndScanners.settingsExtension, name: "Printers & Scanners")
            .menuName == "Printers")
        #expect(IndexedSettingsPage(extensionID: "x", name: "Lock Screen").menuName == "Lock Screen")
    }

    @Test func theSheetSearchesTheListInFrontOfIt() {
        let names = ["Calculator", "Calendar", "Mail"]
        #expect(AppsMenuSheetSearch.matches(names, query: "cal", name: { $0 }) == ["Calculator", "Calendar"])
        #expect(AppsMenuSheetSearch.matches(names, query: "", name: { $0 }) == names)
    }
}

@Suite struct WebPageNamingTests {
    @Test func aNameIsFilledInOnlyWhereThePersonHasNotTypedOne() {
        #expect(WebPageNaming.mayFill(currentName: "", lastFilled: nil))
        #expect(WebPageNaming.mayFill(currentName: "  ", lastFilled: "example.com"))
        #expect(WebPageNaming.mayFill(currentName: "example.com", lastFilled: "example.com"))
        #expect(!WebPageNaming.mayFill(currentName: "My bank", lastFilled: "example.com"))
        #expect(!WebPageNaming.mayFill(currentName: "My bank", lastFilled: nil))
    }

    @Test func theNameIsTheTitleElseTheHost() {
        let url = URL(string: "https://www.example.com/bank")!
        #expect(WebPageNaming.suggestedName(title: "Example Bank | Online banking", url: url) == "Example Bank")
        #expect(WebPageNaming.suggestedName(title: nil, url: url) == "example.com")
        #expect(WebPageNaming.suggestedName(title: "   ", url: url) == "example.com")
    }

    @Test func theTitleIsReadFromThePage() {
        #expect(WebPageNaming.title(fromHTML: "<html><head><TITLE lang=en>\n  Doctor &amp; Clinic\n</title>") == "Doctor & Clinic")
        #expect(WebPageNaming.title(fromHTML: "<title>Caf&#233; &#x2014; Menu</title>") == "Café — Menu")
        #expect(WebPageNaming.title(fromHTML: "<title></title>") == nil)
        #expect(WebPageNaming.title(fromHTML: "<html>no title</html>") == nil)
    }

    @Test func aLongTitleIsMadeShort() {
        #expect(WebPageNaming.shortened("Bank - Sign in") == "Bank")
        #expect(WebPageNaming.shortened("A - B") == "A - B")
        let long = String(repeating: "word ", count: 20)
        #expect((WebPageNaming.shortened(long)?.count ?? 0) <= 40)
    }
}
