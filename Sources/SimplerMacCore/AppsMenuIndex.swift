import Foundation

/// An app found on the Mac, for the Add sheet's list.
public struct IndexedApp: Equatable, Hashable, Sendable, Identifiable {
    public let name: String
    public let path: String
    public let bundleIdentifier: String?
    public var id: String { path }

    public init(name: String, path: String, bundleIdentifier: String?) {
        self.name = name
        self.path = path
        self.bundleIdentifier = bundleIdentifier
    }
}

/// The apps the Add sheet lists: every app in the Mac's application folders, and one level of
/// folders inside them, such as Utilities. Settings walks the folders when the sheet opens; the
/// rules for what it keeps are here.
public enum AppsMenuAppIndex {
    /// The folders to look in, in order of preference when the same app is in two of them.
    public static func folders(home: String) -> [String] {
        ["/Applications", "/System/Applications", (home as NSString).appendingPathComponent("Applications")]
    }

    /// Whether a folder entry is an app to list: an `.app` that is not hidden.
    public static func isApp(fileName: String) -> Bool {
        !fileName.hasPrefix(".") && (fileName as NSString).pathExtension.lowercased() == "app"
    }

    /// Whether a folder entry is a folder to look one level into, such as Utilities: not hidden,
    /// not an app, and not another kind of package.
    public static func isFolderToSearch(fileName: String, isDirectory: Bool, isPackage: Bool) -> Bool {
        isDirectory && !isPackage && !fileName.hasPrefix(".") && !isApp(fileName: fileName)
    }

    /// The list to show: each app once, by bundle ID where it has one, keeping the first found
    /// in folder order; without a blank name; sorted by name as the Finder sorts.
    public static func listed(_ found: [IndexedApp]) -> [IndexedApp] {
        var seenIDs = Set<String>()
        var seenPaths = Set<String>()
        var kept: [IndexedApp] = []
        for app in found {
            let name = app.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seenPaths.insert(app.path).inserted else { continue }
            if let id = app.bundleIdentifier, !seenIDs.insert(id.lowercased()).inserted { continue }
            kept.append(app)
        }
        return kept.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Where an app lives, for the rows in the Add sheet that share a name, such as two copies of
/// one app, or an app and a web app of the same name. Each of those rows shows a short form of
/// its folder under the name; a row whose name is its own shows nothing more.
public enum AppsMenuAppLocations {
    /// The words for each app, by path, that shares its name with another in the list, ignoring
    /// case. Each is the name of the app's folder ("Applications", "Chrome Apps"); where two of
    /// one name are in folders of one name, those two get the folders above as well, with the
    /// person's home folder as "Home" ("Home › Applications").
    ///
    /// `folderName` gives a folder's name as the Finder shows it, from its path. By default it
    /// is the last part without `.localized`.
    public static func labels(
        for apps: [IndexedApp], home: String, folderName: (String) -> String = defaultFolderName
    ) -> [String: String] {
        let groups = Dictionary(grouping: apps) { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var labels: [String: String] = [:]
        for group in groups.values where group.count > 1 {
            let folders = group.map { ($0.path as NSString).deletingLastPathComponent }
            let short = folders.map { folderName($0) }
            for (index, app) in group.enumerated() {
                let clashes = short.indices.contains { $0 != index && short[$0] == short[index] }
                labels[app.path] = clashes ? longForm(of: folders[index], home: home, folderName: folderName) : short[index]
            }
            // Two whose long forms still clash, as two folders with and without `.localized`,
            // show the folder's path.
            let chosen = group.map { labels[$0.path] }
            for (index, app) in group.enumerated()
            where chosen.indices.contains(where: { $0 != index && chosen[$0] == chosen[index] }) {
                labels[app.path] = abbreviated(folders[index], home: home)
            }
        }
        return labels
    }

    /// A folder's last part, without `.localized`, which the Finder hides.
    public static func defaultFolderName(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".localized") ? String(last.dropLast(".localized".count)) : last
    }

    /// Every folder from the top, or from the home folder as "Home", joined by " › ".
    static func longForm(of folder: String, home: String, folderName: (String) -> String) -> String {
        let homePath = (home as NSString).standardizingPath
        var parts: [String] = []
        var path = (folder as NSString).standardizingPath
        while path != "/" && !path.isEmpty {
            if path == homePath {
                parts.append("Home")
                break
            }
            parts.append(folderName(path))
            path = (path as NSString).deletingLastPathComponent
        }
        return parts.reversed().joined(separator: " › ")
    }

    static func abbreviated(_ folder: String, home: String) -> String {
        let homePath = (home as NSString).standardizingPath
        if folder == homePath { return "~" }
        if folder.hasPrefix(homePath + "/") { return "~" + folder.dropFirst(homePath.count) }
        return folder
    }
}

/// A page of System Settings found on the Mac.
public struct IndexedSettingsPage: Equatable, Hashable, Sendable, Identifiable {
    public let extensionID: String
    public let name: String
    public var id: String { extensionID }

    public init(extensionID: String, name: String) {
        self.extensionID = extensionID
        self.name = name
    }

    public var page: SettingsPage { SettingsPage(extensionID: extensionID) }

    /// The name the thing gets in the menu: the page's name, or a known page's shorter name
    /// where it would not fit under an icon ("Printers"). A page that goes by another name on
    /// this Mac, such as "Energy" for the Battery page on a Mac without a battery, keeps it.
    public var menuName: String {
        // System Settings writes "Wi‑Fi" with a hyphen that does not break; the table's plain
        // one is what a search types.
        guard let known = page.known, known.name == name.replacingOccurrences(of: "\u{2011}", with: "-") else { return name }
        return known.menuName
    }
}

/// What a Mac is like, as far as which pages System Settings shows and what it calls them.
///
/// Some extensions list several forms of their page, each with a condition, such as
/// `powersource.battery == YES` for "Battery" and `!= YES` for "Energy", or a form marked
/// hidden for a Mac without a CD or DVD drive. A condition names a fact about the Mac, or a
/// preference the extension names beside it. The app finds the facts it can check
/// (`SettingsPageConditions.Fact`); a fact it cannot check is nil, and leaves the page as
/// System Settings would show it by default.
public struct SettingsPageConditions: Sendable {
    /// The facts the extensions on macOS 27.2 name in their conditions.
    public enum Fact {
        /// The Mac has a battery: "Battery" when it does, "Energy" when it does not.
        public static let battery = "powersource.battery"
        /// The Mac has a CD or DVD drive: "CDs & DVDs" shows only then.
        public static let opticalDrive = "device.cddvd"
        /// The Mac has Touch ID: "Touch ID & Password" when it does, "Login Password" when not.
        /// Not checked; see the README.
        public static let touchID = "device.touchID"
        /// The person is the guest user: no "Touch ID & Password" then.
        public static let guest = "user.isguest"
        /// A mouse is connected: "Mouse" shows only then. Not checked; see the README.
        public static let mouse = "device.mouse"
        /// A trackpad is built in or connected: "Trackpad" shows only then. Read from the I/O
        /// Registry (`SettingsPageConditions.hasTrackpad`).
        public static let trackpad = "device.trackpad"
    }

    /// The HID usage of a touch pad: the Digitizer page (0x0D), usage Touch Pad (0x05).
    public static let touchPadUsage = (page: 0x0D, usage: 0x05)

    /// Whether the Mac has a trackpad, built in or connected, from what can be read without
    /// asking the person anything:
    ///
    /// - a Mac with a battery of its own is a laptop, and every Mac laptop has a trackpad;
    /// - a device the system's drivers mark as a trackpad (`HIDDefaultBehavior` "Trackpad",
    ///   `Accessory Category` "Trackpad", or `TrackpadEmbedded`), as the Magic Trackpad and
    ///   built-in trackpad drivers do;
    /// - a HID device that says it is a touch pad (`DeviceUsagePairs` with `touchPadUsage`).
    public static func hasTrackpad(
        hasBattery: Bool, devicesMarkedTrackpad: Int, hidUsagePairs: [(page: Int, usage: Int)]
    ) -> Bool {
        hasBattery || devicesMarkedTrackpad > 0
            || hidUsagePairs.contains { $0.page == touchPadUsage.page && $0.usage == touchPadUsage.usage }
    }

    /// The facts known, by name. A fact missing here is not known.
    public var facts: [String: Bool]
    /// Reads a preference that a condition names, or nil when it is not set.
    public var preference: @Sendable (_ domain: String, _ key: String) -> Bool?

    public init(facts: [String: Bool], preference: @escaping @Sendable (_ domain: String, _ key: String) -> Bool?) {
        self.facts = facts
        self.preference = preference
    }

    /// No fact known and no preference set: a page that depends on a fact is kept under its
    /// usual name, and one that depends on a preference is shown as if it were unset.
    public static let unknown = SettingsPageConditions(facts: [:], preference: { _, _ in nil })
}

/// Whether System Settings shows an extension's page on this Mac, and under which name.
public enum SettingsPageShowing: Equatable, Sendable {
    /// Shown, under the given name key (`sidebar-name`), or under its usual name for nil.
    case shown(nameKey: String?)
    /// Not shown on this Mac, so its address does nothing.
    case hidden
    /// It depends on a fact that is not known, so it is kept, under its usual name.
    case unsettled
}

/// The pages of System Settings the Add sheet lists: every System Settings extension on the Mac
/// (`/System/Library/ExtensionKit/Extensions/*.appex` whose extension point is
/// `com.apple.Settings.extension.ui`) that says it opens from the `x-apple.systempreferences:`
/// address, with the name System Settings shows.
public enum SettingsPageIndex {
    public static let folder = "/System/Library/ExtensionKit/Extensions"
    public static let extensionPoint = "com.apple.Settings.extension.ui"

    /// Pages left out, with the reason. Each is a page a person setting up a Mac for someone
    /// else would not want, or one that shows only on some Macs.
    public static let leftOut: [String: String] = [
        // Not a page in the sidebar: it lists things to finish setting up, when there are any.
        "com.apple.FollowUpSettings.FollowUpSettingsExtension": "shows only when there is something to finish",
        // Shows only on a Mac managed by an organization.
        "com.apple.Profiles-Settings.extension": "shows only on a managed Mac",
        // For schools: shows only with a school's account.
        "com.apple.Classroom-Settings.extension": "for schools only",
        "com.apple.ClassKit-Settings.extension": "for schools only",
        // A page with no name of its own, part of Privacy & Security.
        "com.apple.SecurityImprovements-Settings.extension": "part of Privacy & Security",
    ]

    /// Names for pages whose extension does not carry one the system would show.
    public static let fallbackNames: [String: String] = [
        "com.apple.HeadphoneSettings": "Headphones",
        "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension": "VPN",
        "com.apple.settings.Storage": "Storage",
        "com.apple.systempreferences.AppleIDSettings": "Apple Account",
        "com.apple.Touch-ID-Settings.extension": "Touch ID & Password",
        "com.apple.Wallpaper-Settings.extension": "Wallpaper",
        "com.apple.BluetoothSettings": "Bluetooth",
    ]

    /// The page an extension's Info.plist describes, or nil for one that is not a page of
    /// System Settings, does not open from the address, is left out, is hidden on this Mac, or
    /// has no name. `localizedName` is the extension's display name in the person's language,
    /// if it has one. `localize` turns a form's name key, such as `ENERGY_SAVER_PREF_TITLE`,
    /// into the words System Settings shows, from the extension's `Localizable` table, or nil
    /// where the table has none. `conditions` is what the Mac is like (see `showing`).
    public static func page(
        info: [String: Any], localizedName: String?, localize: (String) -> String? = { _ in nil },
        conditions: SettingsPageConditions = .unknown
    ) -> IndexedSettingsPage? {
        guard let id = info["CFBundleIdentifier"] as? String,
              let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
              attributes["EXExtensionPointIdentifier"] as? String == extensionPoint,
              let settings = attributes["SettingsExtensionAttributes"] as? [String: Any],
              (settings["allowsXAppleSystemPreferencesURLScheme"] as? Bool) == true,
              leftOut[id] == nil
        else { return nil }
        // The name of the form this Mac shows first, as "Energy" on a Mac without a battery.
        var formName: String?
        switch showing(settings: settings, conditions: conditions) {
        case .hidden: return nil
        case .unsettled: break
        case .shown(let key):
            // A key with no words in the table is the name itself ("Login Password"), unless
            // it is a key in capitals ("BATTERY_PREF_TITLE"), which is no name for people.
            formName = key.flatMap { key in localize(key) ?? (key.contains("_") && !key.contains(where: \.isLowercase) ? nil : key) }
        }
        // Then the system's own name, the tables, and the Info.plist's display name, which is
        // sometimes the program's name ("PowerPreferences") rather than the page's.
        let display = (info["CFBundleDisplayName"] as? String).flatMap { looksInternal($0) ? nil : $0 }
        let candidates: [String?] = [
            formName, localizedName, SettingsPage(extensionID: id).known?.name, fallbackNames[id], display,
        ]
        for candidate in candidates {
            guard let name = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            return IndexedSettingsPage(extensionID: id, name: name)
        }
        return nil
    }

    /// Whether System Settings shows a page on this Mac, and its form's name key, from the
    /// extension's `SettingsExtensionAttributes`.
    ///
    /// An extension with `representations` lists the forms of its page in order, each with a
    /// condition (`predicate`), and System Settings shows the first whose condition holds,
    /// unless that one is marked `hidden`. A condition is one fact compared with YES or NO,
    /// such as `device.cddvd == YES`; a fact named in the form's `values_from_preferences` is
    /// read from that preference, and an unset one is NO. When no form's condition holds, the
    /// page is hidden. When a condition names a fact that is not known, or is written in a way
    /// this does not read, the page is unsettled, and kept as it was before these were read.
    public static func showing(settings: [String: Any], conditions: SettingsPageConditions) -> SettingsPageShowing {
        guard let forms = settings["representations"] as? [[String: Any]], !forms.isEmpty else {
            return .shown(nameKey: nil)
        }
        for form in forms {
            let holds: Bool?
            if let predicate = form["predicate"] as? String {
                let preferences = (form["values_from_preferences"] as? [[String: Any]] ?? []).compactMap { entry -> (String, String)? in
                    guard let domain = entry["domain"] as? String, let key = entry["key"] as? String else { return nil }
                    return (domain, key)
                }
                holds = evaluate(predicate) { fact in
                    if let (domain, key) = preferences.first(where: { $0.1 == fact }) {
                        return conditions.preference(domain, key) ?? false
                    }
                    return conditions.facts[fact]
                }
            } else {
                holds = true
            }
            guard let holds else { return .unsettled }
            guard holds else { continue }
            if (form["hidden"] as? Bool) == true { return .hidden }
            return .shown(nameKey: form["sidebar-name"] as? String)
        }
        return .hidden
    }

    /// Whether a condition such as `device.cddvd == YES` holds, or nil when it names a fact
    /// that is not known or is not one fact compared with YES or NO.
    static func evaluate(_ predicate: String, fact: (String) -> Bool?) -> Bool? {
        for (symbol, equal) in [("!=", false), ("==", true)] {
            let sides = predicate.components(separatedBy: symbol)
            guard sides.count == 2 else { continue }
            let name = sides[0].trimmingCharacters(in: .whitespaces)
            let expected: Bool
            switch sides[1].trimmingCharacters(in: .whitespaces).uppercased() {
            case "YES", "TRUE", "1": expected = true
            case "NO", "FALSE", "0": expected = false
            default: return nil
            }
            guard !name.isEmpty, !name.contains(where: \.isWhitespace), let value = fact(name) else { return nil }
            return (value == expected) == equal
        }
        return nil
    }

    /// Whether a name is a program's own name rather than one for people, such as
    /// "PowerPreferences" or "HeadphoneSettingsExtension": one word, with a lower-case letter
    /// followed by a capital, or ending in "Extension".
    public static func looksInternal(_ name: String) -> Bool {
        if name.contains(where: \.isWhitespace) { return false }
        if name.hasSuffix("Extension") || name.hasSuffix("Ext") { return true }
        let characters = Array(name)
        for index in characters.indices.dropFirst() where characters[index].isUppercase && characters[index - 1].isLowercase {
            return true
        }
        return false
    }

    /// The list to show: each page once, sorted by name. When nothing was found, as when the
    /// folder cannot be read, the pages known by name.
    public static func listed(_ found: [IndexedSettingsPage]) -> [IndexedSettingsPage] {
        var seen = Set<String>()
        var kept = found.filter { seen.insert($0.extensionID).inserted }
        if kept.isEmpty {
            kept = SystemSettingsPage.allCases.map { IndexedSettingsPage(extensionID: $0.settingsExtension, name: $0.name) }
        }
        return kept.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// The Add sheet's search: the list in front of it, by name, as the panel's search matches.
public enum AppsMenuSheetSearch {
    public static func matches<Item>(_ items: [Item], query: String, name: (Item) -> String) -> [Item] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { name($0).range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// Filling in a web page's name from its address. When the address is a web address and the
/// name is empty, the name becomes the site's host at once, then the page's title if a fetch
/// brings one back in time. A name the person typed is never replaced.
public enum WebPageNaming {
    /// How long the sheet waits for a page's title.
    public static let titleTimeout: TimeInterval = 4

    /// Whether the sheet may put a name in: the field is blank, or still holds the name it put
    /// there last. Anything else was typed by the person.
    public static func mayFill(currentName: String, lastFilled: String?) -> Bool {
        let current = currentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return current.isEmpty || current == lastFilled
    }

    /// The name to suggest: the page's title, made short, or the host.
    public static func suggestedName(title: String?, url: URL) -> String {
        if let title = title.flatMap(shortened), !title.isEmpty { return title }
        return WebAddress.suggestedName(for: url)
    }

    /// The text of a page's `<title>`, with entities decoded and space collapsed, or nil.
    public static func title(fromHTML html: String) -> String? {
        guard let open = html.range(of: "<title", options: .caseInsensitive),
              let openEnd = html[open.upperBound...].firstIndex(of: ">"),
              let close = html.range(of: "</title", options: .caseInsensitive, range: html.index(after: openEnd)..<html.endIndex)
        else { return nil }
        let raw = String(html[html.index(after: openEnd)..<close.lowerBound])
        let text = decodeEntities(raw).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    /// A title made into a name: the part before a separator such as " | " or " - ", where
    /// sites add their slogan, and no longer than 40 characters.
    public static func shortened(_ title: String) -> String? {
        var name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in [" | ", " – ", " — ", " - ", " · ", ": "] {
            if let range = name.range(of: separator) {
                let head = name[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                if head.count >= 3 { name = head }
            }
        }
        if name.count > 40 {
            name = String(name.prefix(39)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return name.isEmpty ? nil : name
    }

    static func decodeEntities(_ text: String) -> String {
        var result = text
        for (entity, character) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                                    ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "), ("&ndash;", "–"),
                                    ("&mdash;", "—")] {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        // Numeric entities, such as &#8217; or &#x2019;.
        while let range = result.range(of: "&#[xX]?[0-9a-fA-F]+;", options: .regularExpression) {
            let body = result[range].dropFirst(2).dropLast()
            let value = body.first == "x" || body.first == "X" ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            let replacement = value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }
}
