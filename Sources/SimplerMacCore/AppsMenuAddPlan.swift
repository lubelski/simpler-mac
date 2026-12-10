import Foundation

/// What the Add sheet's button adds, and what it says.
///
/// Adding, the button adds everything pending, whichever part of the sheet is showing: every
/// ticked row in Apps and in Settings, and the web page when its address is a web address. Its
/// number is how many things that is, so "Add 5" adds five. Changing a thing, only the part
/// of that thing counts, a click picks one row in place of the thing, and the button reads
/// "Change".
public struct AppsMenuAddPlan: Equatable, Sendable {
    /// The sheet's three parts.
    public enum Part: String, CaseIterable, Identifiable, Sendable {
        case apps, settings, webPage
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .apps: "Apps"
            case .settings: "Settings"
            case .webPage: "Web Page"
            }
        }
    }

    /// The web page as typed, once its address is a web address and a browser is chosen.
    public struct WebPageDraft: Equatable, Sendable {
        public var address: URL
        /// The name as typed; a blank one becomes the site's host.
        public var name: String
        public var browserBundleIdentifier: String
        public var browserName: String

        public init(address: URL, name: String, browserBundleIdentifier: String, browserName: String) {
            self.address = address
            self.name = name
            self.browserBundleIdentifier = browserBundleIdentifier
            self.browserName = browserName
        }
    }

    /// One thing the button adds, or puts in place of the thing being changed.
    public struct NewThing: Equatable, Sendable {
        public let name: String
        public let kind: AppsMenuThing.Kind
    }

    /// The ticked apps, by path.
    public private(set) var tickedApps: Set<String>
    /// The ticked pages of System Settings, by extension ID.
    public private(set) var tickedSettingsPages: Set<String>
    /// The web page, or nil while its address is not a web address.
    public var webPage: WebPageDraft?
    /// The part of the thing being changed, or nil while adding.
    public let changing: Part?

    public init(
        changing: Part? = nil, tickedApps: Set<String> = [], tickedSettingsPages: Set<String> = [],
        webPage: WebPageDraft? = nil
    ) {
        self.changing = changing
        self.tickedApps = tickedApps
        self.tickedSettingsPages = tickedSettingsPages
        self.webPage = webPage
    }

    public func isTicked(_ key: String, in part: Part) -> Bool {
        switch part {
        case .apps: tickedApps.contains(key)
        case .settings: tickedSettingsPages.contains(key)
        case .webPage: false
        }
    }

    /// A click on a row: ticks or unticks it while adding; picks it alone, or nothing on a
    /// second click, while changing.
    public mutating func tick(_ key: String, in part: Part) {
        switch part {
        case .apps: Self.toggle(key, in: &tickedApps, single: changing != nil)
        case .settings: Self.toggle(key, in: &tickedSettingsPages, single: changing != nil)
        case .webPage: break
        }
    }

    /// Ticks a row whatever it was, as for an app chosen with the open panel: alongside the
    /// other ticks while adding, alone while changing.
    public mutating func select(_ key: String, in part: Part) {
        guard !isTicked(key, in: part) else { return }
        tick(key, in: part)
    }

    private static func toggle(_ key: String, in set: inout Set<String>, single: Bool) {
        if set.contains(key) {
            set.remove(key)
        } else if single {
            set = [key]
        } else {
            set.insert(key)
        }
    }

    /// What the button adds: the ticked apps, then the ticked pages of System Settings, each in
    /// the order of its list, then the web page. Changing, only the changed thing's part.
    /// A tick whose row is not in its list, as before the list has loaded, adds nothing.
    public func newThings(apps: [IndexedApp], settingsPages: [IndexedSettingsPage]) -> [NewThing] {
        var new: [NewThing] = []
        if changing == nil || changing == .apps {
            for app in apps where tickedApps.contains(app.path) {
                new.append(NewThing(
                    name: app.name, kind: .app(.init(path: app.path, bundleIdentifier: app.bundleIdentifier))))
            }
        }
        if changing == nil || changing == .settings {
            for page in settingsPages where tickedSettingsPages.contains(page.extensionID) {
                new.append(NewThing(name: page.menuName, kind: .settingsPage(page.page)))
            }
        }
        if changing == nil || changing == .webPage, let webPage {
            let typed = webPage.name.trimmingCharacters(in: .whitespacesAndNewlines)
            new.append(NewThing(
                name: typed.isEmpty ? WebAddress.suggestedName(for: webPage.address) : typed,
                kind: .webPage(.init(
                    address: webPage.address.absoluteString, browserBundleIdentifier: webPage.browserBundleIdentifier,
                    browserName: webPage.browserName))))
        }
        return new
    }

    /// The button's title for that many things: "Change" while changing, else "Add" with the
    /// number, or plain "Add" while nothing is pending and the button is off.
    public func buttonTitle(count: Int) -> String {
        if changing != nil { return "Change" }
        return count == 0 ? "Add" : "Add \(count)"
    }
}
