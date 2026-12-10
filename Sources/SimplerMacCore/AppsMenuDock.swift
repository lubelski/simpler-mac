import Foundation

/// The Apps Menu's icon in the Dock: one entry in the Dock's `persistent-apps`, the list of
/// apps kept in the Dock, read and written through `com.apple.dock`. The Finder is not in that
/// list, so the first entry sits beside it.
///
/// The edits are pure functions over the list. Every entry that is not the Apps Menu's is
/// handed back as the same object, in the same place, so nothing else in the Dock changes.
/// The Dock's locks (`contents-immutable` and the others) are never read or written here: a
/// write to the list works with them on.
public enum AppsMenuDockTile {
    /// The Dock preferences domain and the key that holds its kept apps.
    public static let domain = "com.apple.dock"
    public static let key = "persistent-apps"

    /// A new entry for the helper at `helperURL`, in the shape the Dock itself writes for an
    /// app: a file tile with the app's address, label and bundle ID. The Dock adds its own
    /// fields (a GUID, a bookmark) when it next starts.
    public static func tile(helperURL: URL) -> [String: Any] {
        [
            "tile-type": "file-tile",
            "tile-data": [
                "file-data": ["_CFURLString": helperURL.absoluteString, "_CFURLStringType": 15],
                "file-label": AppsMenu.helperName,
                "bundle-identifier": AppsMenu.helperBundleIdentifier,
                "file-type": 41,
            ] as [String: Any],
        ]
    }

    /// Whether an entry is the Apps Menu's: its bundle ID is the helper's, or its address ends in
    /// the helper's place inside a Simpler Mac bundle.
    public static func isAppsMenuTile(_ entry: Any) -> Bool {
        guard let entry = entry as? [String: Any], let data = entry["tile-data"] as? [String: Any] else {
            return false
        }
        if data["bundle-identifier"] as? String == AppsMenu.helperBundleIdentifier { return true }
        guard let file = data["file-data"] as? [String: Any], let address = file["_CFURLString"] as? String,
              let url = URL(string: address)
        else { return false }
        let path = url.path(percentEncoded: false)
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        return trimmed.hasSuffix("/" + AppsMenu.helperPathInBundle)
    }

    /// The address an entry opens, or nil.
    static func address(of entry: Any) -> String? {
        guard let entry = entry as? [String: Any], let data = entry["tile-data"] as? [String: Any],
              let file = data["file-data"] as? [String: Any]
        else { return nil }
        return file["_CFURLString"] as? String
    }

    /// The list with the Apps Menu's tile first, or nil when there is nothing to change.
    ///
    /// - With no Apps Menu tile, a new one goes first.
    /// - With one that opens this helper, nothing changes, wherever it sits.
    /// - With one that opens another copy, such as Simpler Mac moved to another folder, that
    ///   entry is replaced in its place by one for this helper.
    public static func adding(helperURL: URL, to apps: [Any]) -> [Any]? {
        let wanted = helperURL.absoluteString
        guard let index = apps.firstIndex(where: isAppsMenuTile) else {
            return [tile(helperURL: helperURL)] + apps
        }
        if sameAddress(address(of: apps[index]), wanted) { return nil }
        var changed = apps
        changed[index] = tile(helperURL: helperURL)
        return changed
    }

    /// The list without any Apps Menu tile, or nil when it has none.
    public static func removing(from apps: [Any]) -> [Any]? {
        let kept = apps.filter { !isAppsMenuTile($0) }
        return kept.count == apps.count ? nil : kept
    }

    /// Whether the list has an Apps Menu tile.
    public static func contains(_ apps: [Any]) -> Bool {
        apps.contains(where: isAppsMenuTile)
    }

    /// Two file addresses name the same folder, with or without the trailing slash the Dock
    /// adds to a folder's address.
    static func sameAddress(_ left: String?, _ right: String) -> Bool {
        guard let left else { return false }
        func trimmed(_ s: String) -> String { s.hasSuffix("/") ? String(s.dropLast()) : s }
        return trimmed(left) == trimmed(right)
    }
}

/// Where the Dock's kept apps are read and written. The app's is `CFPreferences` on
/// `com.apple.dock`. Tests use one in memory, never the real Dock.
@MainActor
public protocol DockAppsStore: AnyObject {
    /// The Dock's `persistent-apps`, read fresh. Nil when it cannot be read as a list.
    func readApps() -> [Any]?
    /// Writes the list back and saves it, for the Dock to read when it next starts.
    func writeApps(_ apps: [Any])
}

/// Puts the Apps Menu's icon in the Dock and takes it out, through a `DockAppsStore`. The
/// caller restarts the Dock when a call says it changed something, so the Dock restarts once
/// per flip of the switch, and never when nothing changed.
@MainActor
public struct AppsMenuDockSetup {
    public let store: DockAppsStore

    public init(store: DockAppsStore) {
        self.store = store
    }

    /// Adds the tile first, unless the Dock has it. True when the list was written.
    @discardableResult
    public func add(helperURL: URL) -> Bool {
        guard let apps = store.readApps(), let changed = AppsMenuDockTile.adding(helperURL: helperURL, to: apps) else {
            return false
        }
        store.writeApps(changed)
        return true
    }

    /// Takes every Apps Menu tile out. True when the list was written.
    @discardableResult
    public func remove() -> Bool {
        guard let apps = store.readApps(), let changed = AppsMenuDockTile.removing(from: apps) else { return false }
        store.writeApps(changed)
        return true
    }

    /// Whether the Dock has the tile. True when the list cannot be read, so a failed read
    /// never counts as the person taking the icon out.
    public func isInDock() -> Bool {
        guard let apps = store.readApps() else { return true }
        return AppsMenuDockTile.contains(apps)
    }
}

/// Watches for the Apps Menu's icon leaving the Dock while the switch is on, such as the
/// person dragging it out of an unlocked Dock. Like the settings simplifications, the person's
/// own change wins: the switch turns itself off, and the Dock is not restarted for it.
///
/// The icon must be missing on `missesBeforeHandingBack` checks in a row, so a read in the
/// moment the Dock rewrites its list as it starts does not count.
public struct AppsMenuDockWatch: Sendable, Equatable {
    public static let missesBeforeHandingBack = 2
    /// Seconds between checks. Each is one read of the Dock's preferences.
    public static let checkInterval: TimeInterval = 5

    public private(set) var misses = 0

    public init() {}

    /// Notes one check. True when the switch should turn itself off.
    public mutating func record(isInDock: Bool) -> Bool {
        misses = isInDock ? 0 : misses + 1
        return misses >= Self.missesBeforeHandingBack
    }
}

/// Which copy of the helper is current. Simpler Mac asks, when it starts, any helper of
/// another build to quit, so the next click on the Dock icon starts the helper that came with
/// this copy. An update replaces the bundle under a running helper, which would otherwise keep
/// running the old code.
public enum AppsMenuHelperBuild {
    /// The distributed notification Simpler Mac posts. Its object is the build that is current.
    /// An empty object asks every helper to quit, for turning the switch off.
    public static let quitNotification = "dev.lubelski.simpler-mac.apps-menu.quit"

    /// A build's identity: its build number and commit, as `scripts/bundle.sh` writes both apps'
    /// Info.plist from the same values.
    public static func identity(info: [String: Any]?) -> String {
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        let commit = info?["SimplerMacGitCommit"] as? String ?? "unknown"
        return "\(build) \(commit)"
    }

    /// Whether a running helper of build `own` should quit when asked with `current`.
    public static func shouldQuit(own: String, current: String) -> Bool {
        current.isEmpty || own != current
    }
}
