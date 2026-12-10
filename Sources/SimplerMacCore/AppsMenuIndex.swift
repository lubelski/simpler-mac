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

    /// The name the thing gets in the menu: a known page's short name, else the page's name.
    public var menuName: String { page.known?.menuName ?? name }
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
    /// System Settings, does not open from the address, is left out, or has no name.
    /// `localizedName` is the extension's display name in the person's language, if it has one.
    public static func page(info: [String: Any], localizedName: String?) -> IndexedSettingsPage? {
        guard let id = info["CFBundleIdentifier"] as? String,
              let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
              attributes["EXExtensionPointIdentifier"] as? String == extensionPoint,
              let settings = attributes["SettingsExtensionAttributes"] as? [String: Any],
              (settings["allowsXAppleSystemPreferencesURLScheme"] as? Bool) == true,
              leftOut[id] == nil
        else { return nil }
        // The system's own name first, then the tables, then the Info.plist's display name,
        // which is sometimes the program's name ("PowerPreferences") rather than the page's.
        let display = (info["CFBundleDisplayName"] as? String).flatMap { looksInternal($0) ? nil : $0 }
        let candidates: [String?] = [localizedName, SettingsPage(extensionID: id).known?.name, fallbackNames[id], display]
        for candidate in candidates {
            guard let name = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            return IndexedSettingsPage(extensionID: id, name: name)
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
