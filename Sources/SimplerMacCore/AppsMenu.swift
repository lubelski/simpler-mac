import Foundation

/// The Apps Menu: one icon in the Dock, beside the Finder, that opens a small panel holding a
/// fixed set of things to open. The things are chosen in Settings. The panel cannot change
/// them: nothing in it can be dragged, removed, renamed or reordered.
///
/// The panel is a second, small app inside Simpler Mac's bundle,
/// `Contents/Helpers/Apps Menu.app`, kept in the Dock. Both apps read the list from one file,
/// `AppsMenuContents`, which Settings writes.
public enum AppsMenu {
    /// The simplification's id. Never change it once shipped: the switch is saved under it.
    public static let id = "apps-menu"

    /// The second app's bundle ID.
    public static let helperBundleIdentifier = "dev.lubelski.simpler-mac.apps-menu"
    /// The second app's name, as the Dock labels it.
    public static let helperName = "Apps Menu"
    /// Where the second app sits inside Simpler Mac's bundle.
    public static let helperPathInBundle = "Contents/Helpers/Apps Menu.app"

    public static let info = SimplificationInfo(
        id: id,
        name: "Put an Apps Menu in the Dock",
        shortName: "Apps Menu",
        symbolName: "square.grid.2x2",
        summary: "One icon beside the Finder opens the apps, web pages and settings in everyday use.",
        explanation: """
            Launchpad is gone, and the Applications folder shows every app there is. While this \
            switch is on, one icon sits in the Dock beside the Finder. A click on it opens a \
            small panel with only the things chosen here, and a click on one of them opens it. \
            Turning the switch off takes the icon out of the Dock. The Dock disappears for a \
            moment either way.
            """,
        stateWhileOn: "In the Dock",
        stateWhileOff: "Not in the Dock",
        needsAccessibility: false,
        isOnByDefault: false)
}

/// How the panel shows its things: icons in a grid of four across, or a list of names.
public enum AppsMenuLayout: String, Codable, Sendable, CaseIterable, Identifiable {
    case grid
    case list

    public var id: String { rawValue }

    /// "Grid" or "List", for the control in Settings.
    public var title: String {
        switch self {
        case .grid: "Grid"
        case .list: "List"
        }
    }
}

/// One thing in the Apps Menu: an app, a web page, or a page of System Settings.
///
/// To add a fourth kind, such as a folder in the Finder, add a case to `Kind`, its key in the
/// encoding below, its words in `kindDescription`, and its icon and opening in the app.
public struct AppsMenuThing: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    /// The name the panel shows under the icon, and that the search field matches.
    public var name: String
    public var kind: Kind
    /// The labeled section the thing sits in, or nil for none. See `AppsMenuSections`.
    public var section: String?

    public init(id: UUID = UUID(), name: String, kind: Kind, section: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.section = section
    }

    public enum Kind: Equatable, Hashable, Sendable {
        case app(App)
        case webPage(WebPage)
        case settingsPage(SettingsPage)
    }

    /// An app, found by where it was when it was added, and by its bundle ID if it moved.
    public struct App: Equatable, Hashable, Sendable {
        public var path: String
        public var bundleIdentifier: String?
        /// What a click does, for an app that can open a new window or tab
        /// (`AppsMenuNewWindowApps`). Nil, the same as `.openApp`, opens the app as before.
        public var whenClicked: AppsMenuClickChoice?

        public init(path: String, bundleIdentifier: String?, whenClicked: AppsMenuClickChoice? = nil) {
            self.path = path
            self.bundleIdentifier = bundleIdentifier
            self.whenClicked = whenClicked == .openApp ? nil : whenClicked
        }
    }

    /// A web page, and the browser it opens in. It opens in that browser, not the default one.
    public struct WebPage: Equatable, Hashable, Codable, Sendable {
        /// The full address, such as `https://example.com/bank`.
        public var address: String
        public var browserBundleIdentifier: String
        /// The browser's name when the page was added, for Settings when the browser is gone.
        public var browserName: String

        public init(address: String, browserBundleIdentifier: String, browserName: String) {
            self.address = address
            self.browserBundleIdentifier = browserBundleIdentifier
            self.browserName = browserName
        }
    }

    /// The words Settings shows at the right of the thing in its list.
    public var kindDescription: String {
        switch kind {
        case .app(let app):
            switch AppsMenuNewWindowApps.choice(for: app) {
            case .openApp: "App"
            case .newWindow: "App, new window each time"
            case .newTab: "App, new tab each time"
            }
        case .webPage(let page): "Web page, opens in \(page.browserName)"
        case .settingsPage: "Page of System Settings"
        }
    }

    /// The letter on the plain tile a web page shows while it has no picture of its own.
    public var initial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }
}

/// A page of System Settings, named by the bundle ID of the System Settings extension that draws
/// it, such as `com.apple.wifi-settings-extension`. Any page the Mac has, found by
/// `SettingsPageIndex`; the pages in `SystemSettingsPage` are the ones known by name.
///
/// In the file it is one string: a known page's short name, as 0.8.0 wrote it ("wifi"), so
/// that copy still reads it, or the extension's bundle ID for any other page.
public struct SettingsPage: Hashable, Sendable, Codable {
    public let extensionID: String

    public init(extensionID: String) {
        self.extensionID = extensionID
    }

    public init(_ known: SystemSettingsPage) {
        extensionID = known.settingsExtension
    }

    /// The page in the known table, if it is one.
    public var known: SystemSettingsPage? {
        SystemSettingsPage.allCases.first { $0.settingsExtension == extensionID }
    }

    /// The address that opens the page in System Settings.
    public var address: URL? { URL(string: "x-apple.systempreferences:\(extensionID)") }

    /// The SF Symbol on the small badge over the System Settings icon.
    public var symbolName: String { known?.symbolName ?? "gearshape.fill" }

    public init(from decoder: Decoder) throws {
        let stored = try decoder.singleValueContainer().decode(String.self)
        if let known = SystemSettingsPage(rawValue: stored) {
            self.init(known)
        } else if stored.contains("."), !stored.contains(where: \.isWhitespace) {
            self.init(extensionID: stored)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a settings page: \(stored)"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(known?.rawValue ?? extensionID)
    }
}

/// The pages of System Settings known by name: the fifteen the first version offered. A page
/// found on the Mac uses the system's own name; this table names a page the system does not,
/// gives each known page its badge symbol, and stays the list when the Mac's pages cannot be
/// read.
///
/// Each opens through `x-apple.systempreferences:<extension>`, where the extension is the
/// bundle ID of the System Settings extension that draws the page. The IDs were read from the
/// extensions in `/System/Library/ExtensionKit/Extensions` on macOS 27.2.
public enum SystemSettingsPage: String, Codable, Sendable, CaseIterable, Identifiable {
    case wifi
    case bluetooth
    case network
    case sound
    case displays
    case wallpaper
    case appearance
    case notifications
    case printersAndScanners
    case keyboard
    case mouse
    case trackpad
    case battery
    case dateAndTime
    case softwareUpdate

    public var id: String { rawValue }

    /// The page's name, as System Settings' sidebar shows it on a Mac that has the hardware.
    /// The Mac's own name for it comes first where it differs, such as "Energy" for Battery on
    /// a Mac without a battery (`SettingsPageIndex`).
    public var name: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .bluetooth: "Bluetooth"
        case .network: "Network"
        case .sound: "Sound"
        case .displays: "Displays"
        case .wallpaper: "Wallpaper"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .printersAndScanners: "Printers & Scanners"
        case .keyboard: "Keyboard"
        case .mouse: "Mouse"
        case .trackpad: "Trackpad"
        case .battery: "Battery"
        case .dateAndTime: "Date & Time"
        case .softwareUpdate: "Software Update"
        }
    }

    /// The name the thing gets in the menu: the page's name, shortened where it would not fit
    /// under an icon in the panel's grid.
    public var menuName: String {
        switch self {
        case .printersAndScanners: "Printers"
        case .softwareUpdate: "Updates"
        default: name
        }
    }

    /// The SF Symbol on the small badge over the System Settings icon.
    public var symbolName: String {
        switch self {
        case .wifi: "wifi"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .network: "network"
        case .sound: "speaker.wave.2.fill"
        case .displays: "display"
        case .wallpaper: "photo"
        case .appearance: "circle.lefthalf.filled"
        case .notifications: "bell.badge.fill"
        case .printersAndScanners: "printer.fill"
        case .keyboard: "keyboard"
        case .mouse: "computermouse.fill"
        case .trackpad: "rectangle.and.hand.point.up.left.fill"
        // A bolt, not a battery: on a Mac without a battery this page is "Energy".
        case .battery: "bolt.fill"
        case .dateAndTime: "clock.fill"
        case .softwareUpdate: "arrow.down.circle.fill"
        }
    }

    /// The bundle ID of the System Settings extension that draws the page.
    public var settingsExtension: String {
        switch self {
        case .wifi: "com.apple.wifi-settings-extension"
        case .bluetooth: "com.apple.BluetoothSettings"
        case .network: "com.apple.Network-Settings.extension"
        case .sound: "com.apple.Sound-Settings.extension"
        case .displays: "com.apple.Displays-Settings.extension"
        case .wallpaper: "com.apple.Wallpaper-Settings.extension"
        case .appearance: "com.apple.Appearance-Settings.extension"
        case .notifications: "com.apple.Notifications-Settings.extension"
        case .printersAndScanners: "com.apple.Print-Scan-Settings.extension"
        case .keyboard: "com.apple.Keyboard-Settings.extension"
        case .mouse: "com.apple.Mouse-Settings.extension"
        case .trackpad: "com.apple.Trackpad-Settings.extension"
        case .battery: "com.apple.Battery-Settings.extension"
        case .dateAndTime: "com.apple.Date-Time-Settings.extension"
        case .softwareUpdate: "com.apple.Software-Update-Settings.extension"
        }
    }

    /// The address that opens the page in System Settings.
    public var address: URL {
        URL(string: "x-apple.systempreferences:\(settingsExtension)")!
    }
}

/// Everything the Apps Menu keeps: how the panel shows its things, and the things, in the order
/// they were added. One JSON file, which Settings writes and the panel reads each time it opens.
///
/// The things are kept in the order they were added, and the sections in the person's order. A
/// section stays until it is removed, even with nothing in it. Every change goes through this
/// type, which keeps the list of sections true to the things. See `AppsMenuSections` for the
/// changes and the grouping.
public struct AppsMenuContents: Equatable, Sendable {
    public var layout: AppsMenuLayout
    public private(set) var sections: [String]
    public private(set) var things: [AppsMenuThing]

    public init(layout: AppsMenuLayout = .grid, sections: [String] = [], things: [AppsMenuThing] = []) {
        self.layout = layout
        self.things = things
        self.sections = AppsMenuSections.normalized(sections: sections, things: things)
    }

    public static let empty = AppsMenuContents()

    /// Changes the things and keeps the sections true to them.
    mutating func update(_ change: (inout [AppsMenuThing], inout [String]) -> Void) {
        var things = things
        var sections = sections
        change(&things, &sections)
        self.things = things
        self.sections = AppsMenuSections.normalized(sections: sections, things: things)
    }
}

extension AppsMenuContents: Codable {
    private enum CodingKeys: String, CodingKey { case version, layout, sections, things }

    /// The file's format. Raise it only for a change an older copy would misread. Sections were
    /// added without raising it: 0.8.0 reads a file with them and ignores them.
    public static let formatVersion = 1

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let layout = (try? container.decode(AppsMenuLayout.self, forKey: .layout)) ?? .grid
        // One thing this copy cannot read, such as a kind added in a later version, is left out
        // rather than losing the whole list. A list of sections that cannot be read is rebuilt
        // from the things.
        let entries = (try? container.decode([Lossy].self, forKey: .things)) ?? []
        let sections = (try? container.decode([String].self, forKey: .sections)) ?? []
        self.init(layout: layout, sections: sections, things: entries.compactMap(\.thing))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .version)
        try container.encode(layout, forKey: .layout)
        try container.encode(sections, forKey: .sections)
        try container.encode(things, forKey: .things)
    }

    private struct Lossy: Decodable {
        let thing: AppsMenuThing?
        init(from decoder: Decoder) throws {
            thing = try? AppsMenuThing(from: decoder)
        }
    }

    /// The contents read from the file's bytes. Empty for a file that is not there or cannot be
    /// read at all, so the panel always has something to show.
    public static func decoded(from data: Data?) -> AppsMenuContents {
        guard let data, let contents = try? JSONDecoder().decode(AppsMenuContents.self, from: data) else {
            return .empty
        }
        return contents
    }

    /// The bytes to write: sorted keys and indentation, so the file reads well if opened.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

extension AppsMenuThing: Codable {
    private enum CodingKeys: String, CodingKey { case id, name, kind, section, app, webPage, settingsPage }
    private enum KindKey: String, Codable { case app, webPage, settingsPage }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        // A section that is not a string reads as none, rather than losing the thing.
        section = AppsMenuSections.cleaned((try? container.decodeIfPresent(String.self, forKey: .section)) ?? nil)
        switch try container.decode(KindKey.self, forKey: .kind) {
        case .app: kind = .app(try container.decode(App.self, forKey: .app))
        case .webPage: kind = .webPage(try container.decode(WebPage.self, forKey: .webPage))
        case .settingsPage: kind = .settingsPage(try container.decode(SettingsPage.self, forKey: .settingsPage))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(section, forKey: .section)
        switch kind {
        case .app(let app):
            try container.encode(KindKey.app, forKey: .kind)
            try container.encode(app, forKey: .app)
        case .webPage(let page):
            try container.encode(KindKey.webPage, forKey: .kind)
            try container.encode(page, forKey: .webPage)
        case .settingsPage(let page):
            try container.encode(KindKey.settingsPage, forKey: .kind)
            try container.encode(page, forKey: .settingsPage)
        }
    }
}

extension AppsMenuThing.App: Codable {
    private enum CodingKeys: String, CodingKey { case path, bundleIdentifier, whenClicked }

    /// `whenClicked` is written only when it is not the default, so a list where no app has a
    /// choice is written as before. A value this copy does not know, such as one a later
    /// version adds, reads as the default rather than losing the app. Keys this copy does not
    /// know are ignored, which is how 0.11 and earlier read an app with `whenClicked`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        bundleIdentifier = try container.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        let stored = (try? container.decodeIfPresent(String.self, forKey: .whenClicked)) ?? nil
        let choice = stored.flatMap(AppsMenuClickChoice.init(rawValue:))
        whenClicked = choice == .openApp ? nil : choice
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encodeIfPresent(bundleIdentifier, forKey: .bundleIdentifier)
        if let whenClicked, whenClicked != .openApp { try container.encode(whenClicked.rawValue, forKey: .whenClicked) }
    }
}

/// The search field at the top of the panel. It looks only at the things in the menu, by name.
public enum AppsMenuFilter {
    /// The things whose name holds the typed text, ignoring case and accents, in the menu's
    /// order. All of them for an empty or blank query.
    public static func matches(_ things: [AppsMenuThing], query: String) -> [AppsMenuThing] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return things }
        return things.filter {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// What Return opens: the first match, or nothing.
    public static func firstMatch(_ things: [AppsMenuThing], query: String) -> AppsMenuThing? {
        matches(things, query: query).first
    }
}

/// The words the panel and the Settings page show about the list.
public enum AppsMenuWords {
    /// The panel's one line when nothing matches the search, with the typed text.
    public static func nothingMatches(_ query: String) -> String {
        "Nothing in the Apps Menu matches “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”."
    }

    /// The panel's one line when the menu holds nothing.
    public static let panelEmpty = "Nothing is in the Apps Menu yet. Add things to it in Simpler Mac’s Settings."

    /// The Settings page's line where the things would be.
    public static let settingsEmpty = "Nothing is in the Apps Menu yet. Add an app, a web page or a page of System Settings with the button below."

    /// Where a section with nothing in it would show its things, in Settings.
    public static let emptySection = "Nothing here yet. Drag a thing here to move it in."

    /// The one line in Edit Sections about removing a section.
    public static let removingASection = "Removing a section moves its things to Unfiled."

    /// The help under the things in Settings.
    public static let settingsHelp = "Right-click a thing to change or remove it."

    /// The count beside "In the menu": "1 thing", "6 things".
    public static func count(_ number: Int) -> String {
        switch number {
        case 0: "Empty"
        case 1: "1 thing"
        default: "\(number) things"
        }
    }
}

/// Checks a web address typed in Settings and makes it whole.
public enum WebAddress {
    /// The address to keep, with `https://` added when no scheme was typed. Nil for text that
    /// is not a web address: no host, a space inside, or a scheme other than http or https.
    public static func normalized(_ typed: String) -> URL? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        return url
    }

    /// A name for a page the person did not name: its host without `www.`.
    public static func suggestedName(for url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
