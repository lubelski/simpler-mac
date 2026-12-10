import Foundation
import Testing
@testable import SimplerMacCore

private let chromeID = "com.google.Chrome"
private let iTermID = "com.googlecode.iterm2"

private func app(_ id: String?, _ choice: AppsMenuClickChoice? = nil) -> AppsMenuThing.App {
    AppsMenuThing.App(path: "/Applications/Example.app", bundleIdentifier: id, whenClicked: choice)
}

@Suite struct AppsMenuNewWindowTableTests {
    @Test func chromeOffersANewWindowAndANewTab() {
        let chrome = AppsMenuNewWindowApps.entry(for: chromeID)
        #expect(chrome?.choices == [.newWindow, .newTab])
        #expect(chrome?.requests[.newTab] == .openAddress("chrome://newtab"))
        #expect(chrome?.requests[.newWindow] == .newLaunch(arguments: ["--new-window"]))
        #expect(chrome?.chromeLocalState == "Library/Application Support/Google/Chrome/Local State")
    }

    @Test func iTerm2AsksThroughItsServices() {
        let iTerm = AppsMenuNewWindowApps.entry(for: iTermID)
        #expect(iTerm?.choices == [.newWindow, .newTab])
        #expect(iTerm?.requests[.newWindow] == .service("New iTerm2 Window Here"))
        #expect(iTerm?.requests[.newTab] == .service("New iTerm2 Tab Here"))
        #expect(iTerm?.chromeLocalState == nil)
    }

    @Test func everyEntryCanAskForEachChoiceItOffers() {
        for entry in AppsMenuNewWindowApps.all {
            #expect(!entry.choices.contains(.openApp))
            for choice in entry.choices { #expect(entry.requests[choice] != nil) }
        }
        #expect(Set(AppsMenuNewWindowApps.all.map(\.bundleIdentifier)).count == AppsMenuNewWindowApps.all.count)
    }

    @Test func theMenuOffersOnlyTheChoicesAnAppHas() {
        #expect(AppsMenuNewWindowApps.choices(for: chromeID) == [.openApp, .newWindow, .newTab])
        #expect(AppsMenuNewWindowApps.choices(for: "COM.GOOGLE.CHROME") == [.openApp, .newWindow, .newTab])
        #expect(AppsMenuNewWindowApps.choices(for: "com.apple.mail") == [.openApp])
        #expect(AppsMenuNewWindowApps.choices(for: nil) == [.openApp])
        #expect(AppsMenuNewWindowApps.offersChoices(app(iTermID)))
        #expect(!AppsMenuNewWindowApps.offersChoices(app("com.apple.mail")))
        #expect(AppsMenuClickChoice.allCases.map(\.title) == ["Open the App", "Open a New Window", "Open a New Tab"])
    }

    @Test func theChoiceInEffectIsOneTheAppOffers() {
        #expect(AppsMenuNewWindowApps.choice(for: app(chromeID, .newTab)) == .newTab)
        #expect(AppsMenuNewWindowApps.choice(for: app(chromeID)) == .openApp)
        // A choice stored on an app that no longer offers it, or never did, opens the app.
        #expect(AppsMenuNewWindowApps.choice(for: app("com.apple.mail", .newWindow)) == .openApp)
        #expect(AppsMenuNewWindowApps.choice(for: app(nil, .newWindow)) == .openApp)
    }

    @Test func theListSaysWhatAClickDoes() {
        func words(_ app: AppsMenuThing.App) -> String { AppsMenuThing(name: "X", kind: .app(app)).kindDescription }
        #expect(words(app(chromeID, .newWindow)) == "App, new window each time")
        #expect(words(app(iTermID, .newTab)) == "App, new tab each time")
        #expect(words(app(chromeID)) == "App")
        #expect(words(app("com.apple.mail", .newTab)) == "App")
    }
}

@Suite struct AppsMenuClickPlanTests {
    @Test func aRunningAppWithAChoiceIsAskedForIt() {
        #expect(AppsMenuClickPlan.plan(for: app(iTermID, .newWindow), isRunning: true)
            == .request(.service("New iTerm2 Window Here")))
        #expect(AppsMenuClickPlan.plan(for: app(iTermID, .newTab), isRunning: true) == .request(.service("New iTerm2 Tab Here")))
        #expect(AppsMenuClickPlan.plan(for: app(chromeID, .newTab), isRunning: true) == .request(.openAddress("chrome://newtab")))
        #expect(AppsMenuClickPlan.plan(for: app(chromeID, .newWindow), isRunning: true, chromeLocalState: nil)
            == .request(.newLaunch(arguments: ["--new-window"])))
    }

    /// A freshly opened app shows a window by itself.
    @Test func anAppThatIsNotRunningIsOpenedThePlainWay() {
        for choice in AppsMenuClickChoice.allCases {
            #expect(AppsMenuClickPlan.plan(for: app(chromeID, choice), isRunning: false) == .openApp)
            #expect(AppsMenuClickPlan.plan(for: app(iTermID, choice), isRunning: false) == .openApp)
        }
    }

    @Test func noChoiceOrAnAppNotInTheTableOpensTheApp() {
        #expect(AppsMenuClickPlan.plan(for: app(chromeID), isRunning: true) == .openApp)
        #expect(AppsMenuClickPlan.plan(for: app(chromeID, .openApp), isRunning: true) == .openApp)
        #expect(AppsMenuClickPlan.plan(for: app("com.apple.mail", .newWindow), isRunning: true) == .openApp)
        #expect(AppsMenuClickPlan.plan(for: app(nil, .newTab), isRunning: true) == .openApp)
    }

    @Test func aChromeNewWindowNamesTheProfileUsedLastWhenThereAreSeveral() {
        let state = Data(#"{"profile": {"last_used": "Profile 1", "info_cache": {"Default": {}, "Profile 1": {}}}}"#.utf8)
        #expect(AppsMenuClickPlan.plan(for: app(chromeID, .newWindow), isRunning: true, chromeLocalState: state)
            == .request(.newLaunch(arguments: ["--new-window", "--profile-directory=Profile 1"])))
        // The file is used only for a Chrome new window.
        #expect(AppsMenuClickPlan.plan(for: app(chromeID, .newTab), isRunning: true, chromeLocalState: state)
            == .request(.openAddress("chrome://newtab")))
    }
}

@Suite struct ChromeProfilesTests {
    private let base = ["--new-window"]
    private func arguments(_ json: String?) -> [String] {
        ChromeProfiles.newWindowArguments(base: base, localState: json.map { Data($0.utf8) })
    }

    @Test func severalProfilesNameTheOneUsedLast() {
        #expect(arguments(#"{"profile": {"last_used": "Profile 2", "info_cache": {"Default": {"name": "Person 1"}, "Profile 2": {"name": "Person 2"}}}}"#)
            == ["--new-window", "--profile-directory=Profile 2"])
    }

    @Test func oneProfileOrNoFileNamesNone() {
        #expect(arguments(#"{"profile": {"last_used": "Default", "info_cache": {"Default": {}}}}"#) == base)
        #expect(arguments(nil) == base)
        #expect(arguments(#"{"profile": {}}"#) == base)
        #expect(arguments(#"{}"#) == base)
    }

    @Test func badJSONNamesNone() {
        #expect(arguments("not json") == base)
        #expect(arguments("") == base)
        #expect(arguments(#"["profile"]"#) == base)
        #expect(arguments(#"{"profile": {"info_cache": ["Default", "Profile 1"]}}"#) == base)
        #expect(arguments(#"{"profile": "Default"}"#) == base)
    }

    @Test func withoutAUsableLastUsedDefaultThenTheFirstByName() {
        #expect(arguments(#"{"profile": {"info_cache": {"Profile 1": {}, "Default": {}}}}"#)
            == ["--new-window", "--profile-directory=Default"])
        #expect(arguments(#"{"profile": {"last_used": "Gone", "info_cache": {"Profile 3": {}, "Profile 1": {}}}}"#)
            == ["--new-window", "--profile-directory=Profile 1"])
        #expect(arguments(#"{"profile": {"last_used": 7, "info_cache": {"Profile 3": {}, "Profile 1": {}}}}"#)
            == ["--new-window", "--profile-directory=Profile 1"])
        #expect(arguments(#"{"profile": {"last_used": "  ", "info_cache": {"Default": {}, "Profile 1": {}}}}"#)
            == ["--new-window", "--profile-directory=Default"])
    }
}

@Suite struct AppsMenuClickChoiceFileTests {
    private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private func thing(_ choice: AppsMenuClickChoice?) -> AppsMenuThing {
        AppsMenuThing(id: id, name: "Google Chrome", kind: .app(.init(
            path: "/Applications/Google Chrome.app", bundleIdentifier: chromeID, whenClicked: choice)))
    }

    @Test func theChoiceRoundTripsThroughTheFile() throws {
        for choice in [AppsMenuClickChoice.newWindow, .newTab] {
            let contents = AppsMenuContents(things: [thing(choice)])
            let data = try contents.encoded()
            #expect(String(decoding: data, as: UTF8.self).contains("\"whenClicked\" : \"\(choice.rawValue)\""))
            #expect(AppsMenuContents.decoded(from: data) == contents)
        }
    }

    /// Opening the app is the default and is not written, so the file is as before.
    @Test func theDefaultIsNotWritten() throws {
        for choice in [nil, AppsMenuClickChoice.openApp] {
            let text = String(decoding: try AppsMenuContents(things: [thing(choice)]).encoded(), as: UTF8.self)
            #expect(!text.contains("whenClicked"))
        }
        #expect(thing(.openApp) == thing(nil))
    }

    /// A list written before the choice existed reads the same.
    @Test func anOlderListReadsAsOpenTheApp() {
        let json = """
            {"version": 1, "layout": "list", "things": [
              {"id": "00000000-0000-0000-0000-000000000001", "name": "Google Chrome", "kind": "app",
               "app": {"path": "/Applications/Google Chrome.app", "bundleIdentifier": "com.google.Chrome"}}
            ]}
            """
        let contents = AppsMenuContents.decoded(from: Data(json.utf8))
        #expect(contents.things == [thing(nil)])
    }

    /// A choice a later version adds, or a value of the wrong type, reads as the default and
    /// keeps the app; so does an unknown key beside it, as 0.11 reads this version's file.
    @Test func anUnknownChoiceKeepsTheApp() {
        let json = """
            {"version": 1, "layout": "list", "things": [
              {"id": "00000000-0000-0000-0000-000000000001", "name": "Google Chrome", "kind": "app",
               "app": {"path": "/Applications/Google Chrome.app", "bundleIdentifier": "com.google.Chrome",
                       "whenClicked": "newSession", "somethingLater": 3}},
              {"id": "00000000-0000-0000-0000-000000000002", "name": "iTerm2", "kind": "app",
               "app": {"path": "/Applications/iTerm.app", "bundleIdentifier": "com.googlecode.iterm2", "whenClicked": 12}}
            ]}
            """
        let contents = AppsMenuContents.decoded(from: Data(json.utf8))
        #expect(contents.things.count == 2)
        #expect(contents.things.allSatisfy { if case .app(let app) = $0.kind { app.whenClicked == nil } else { false } })
    }

    /// What 0.11 does with this version's file: its `App` was a plain `Codable` struct, and
    /// `JSONDecoder` ignores keys a type does not name.
    @Test func aDecoderWithoutTheChoiceIgnoresIt() throws {
        struct OldApp: Decodable, Equatable { var path: String; var bundleIdentifier: String? }
        let data = try JSONEncoder().encode(AppsMenuThing.App(
            path: "/Applications/Google Chrome.app", bundleIdentifier: chromeID, whenClicked: .newWindow))
        #expect(String(decoding: data, as: UTF8.self).contains("whenClicked"))
        #expect(try JSONDecoder().decode(OldApp.self, from: data)
            == OldApp(path: "/Applications/Google Chrome.app", bundleIdentifier: chromeID))
    }

    @Test func settingTheChoiceKeepsOnlyOneTheAppOffers() {
        var contents = AppsMenuContents(things: [thing(nil), AppsMenuThing(name: "Mail", kind: .app(.init(
            path: "/System/Applications/Mail.app", bundleIdentifier: "com.apple.mail")))])
        contents.setWhenClicked(id, to: .newTab)
        #expect(AppsMenuNewWindowApps.choice(for: app(of: contents.things[0])) == .newTab)
        contents.setWhenClicked(id, to: .openApp)
        #expect(app(of: contents.things[0]).whenClicked == nil)
        contents.setWhenClicked(contents.things[1].id, to: .newWindow)
        #expect(app(of: contents.things[1]).whenClicked == nil)
    }

    /// Change… keeps the choice while the thing is still the same app.
    @Test func changingTheAppsNameKeepsItsChoice() {
        var contents = AppsMenuContents(things: [thing(.newWindow)])
        contents.replace(AppsMenuThing(id: id, name: "Browser", kind: .app(.init(
            path: "/Applications/Google Chrome.app", bundleIdentifier: chromeID))))
        #expect(contents.things[0].name == "Browser")
        #expect(app(of: contents.things[0]).whenClicked == .newWindow)
        contents.replace(AppsMenuThing(id: id, name: "Mail", kind: .app(.init(
            path: "/System/Applications/Mail.app", bundleIdentifier: "com.apple.mail"))))
        #expect(app(of: contents.things[0]).whenClicked == nil)
    }

    private func app(of thing: AppsMenuThing) -> AppsMenuThing.App {
        guard case .app(let app) = thing.kind else { fatalError("not an app") }
        return app
    }
}
