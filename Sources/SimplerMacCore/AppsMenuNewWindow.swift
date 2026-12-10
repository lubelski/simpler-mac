import Foundation

/// What a click on an app in the Apps Menu does: bring the app forward, as always, or, for an
/// app that can (`AppsMenuNewWindowApps`), open a new window or a new tab in it each time.
/// Chosen per app in Settings. Stored on the app as `whenClicked`.
public enum AppsMenuClickChoice: String, Sendable, CaseIterable, Identifiable {
    case openApp
    case newWindow
    case newTab

    public var id: String { rawValue }

    /// The words in the "When Clicked" menu in Settings.
    public var title: String {
        switch self {
        case .openApp: "Open the App"
        case .newWindow: "Open a New Window"
        case .newTab: "Open a New Tab"
        }
    }
}

/// How the Apps Menu asks a running app for a new window or tab. None of them is AppleScript or
/// an Apple Event to the other app, which would make macOS ask the person for permission.
public enum AppsMenuNewWindowRequest: Equatable, Sendable {
    /// Open this address with the app, as `open -a <app> <address>` does.
    case openAddress(String)
    /// Launch the app again with these arguments, as a new instance that hands them to the
    /// running one, as `open -na <app> --args …` does (`NSWorkspace.OpenConfiguration` with
    /// `arguments` and `createsNewApplicationInstance`).
    case newLaunch(arguments: [String])
    /// Perform the app's macOS service of this name (`NSPerformService`), with the home folder
    /// as text on a pasteboard of its own.
    case service(String)
}

/// The apps that can open a new window or tab, by bundle ID, with the choices each offers and
/// how each is asked for. To add an app, add one entry to `all`.
public struct AppsMenuNewWindowApp: Equatable, Sendable {
    public let bundleIdentifier: String
    /// The choices the app offers besides opening the app, in the order the menu lists them.
    public let choices: [AppsMenuClickChoice]
    /// How each choice is asked for. A Chrome new window is completed by
    /// `ChromeProfiles.newWindowArguments`, which names the profile used last.
    public let requests: [AppsMenuClickChoice: AppsMenuNewWindowRequest]
    /// Chrome's `Local State` file, under the home folder, for the profile to open a new window
    /// in. Nil for an app that needs none.
    public let chromeLocalState: String?

    public init(
        bundleIdentifier: String, choices: [AppsMenuClickChoice], requests: [AppsMenuClickChoice: AppsMenuNewWindowRequest],
        chromeLocalState: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.choices = choices
        self.requests = requests
        self.chromeLocalState = chromeLocalState
    }
}

public enum AppsMenuNewWindowApps {
    public static let chrome = AppsMenuNewWindowApp(
        bundleIdentifier: "com.google.Chrome",
        choices: [.newWindow, .newTab],
        requests: [
            .newTab: .openAddress("chrome://newtab"),
            .newWindow: .newLaunch(arguments: ["--new-window"]),
        ],
        chromeLocalState: "Library/Application Support/Google/Chrome/Local State")

    public static let iTerm2 = AppsMenuNewWindowApp(
        bundleIdentifier: "com.googlecode.iterm2",
        choices: [.newWindow, .newTab],
        requests: [
            .newWindow: .service("New iTerm2 Window Here"),
            .newTab: .service("New iTerm2 Tab Here"),
        ])

    public static let all: [AppsMenuNewWindowApp] = [chrome, iTerm2]

    /// The entry for an app, by bundle ID, ignoring case, or nil for an app not in the table.
    public static func entry(for bundleIdentifier: String?) -> AppsMenuNewWindowApp? {
        guard let bundleIdentifier else { return nil }
        return all.first { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
    }

    /// Every choice the app offers, "Open the App" first; only that for an app not in the
    /// table.
    public static func choices(for bundleIdentifier: String?) -> [AppsMenuClickChoice] {
        [.openApp] + (entry(for: bundleIdentifier)?.choices ?? [])
    }

    /// Whether Settings offers the "When Clicked" choices for the app.
    public static func offersChoices(_ app: AppsMenuThing.App) -> Bool {
        entry(for: app.bundleIdentifier) != nil
    }

    /// The choice in effect: the stored one when the app offers it, else open the app.
    public static func choice(for app: AppsMenuThing.App) -> AppsMenuClickChoice {
        guard let stored = app.whenClicked, let entry = entry(for: app.bundleIdentifier), entry.choices.contains(stored)
        else { return .openApp }
        return stored
    }
}

/// What a click on an app does now.
///
/// - The app is opened the plain way unless a new window or tab is chosen, the app offers it,
///   and the app is running. A freshly opened app shows a window by itself.
/// - When the request fails, the app is opened the plain way, so a click always opens
///   something (`AppsMenuOpener`).
public enum AppsMenuClickPlan: Equatable, Sendable {
    case openApp
    case request(AppsMenuNewWindowRequest)

    /// - Parameter chromeLocalState: the contents of Chrome's `Local State` file, or nil when it
    ///   cannot be read; used only for a Chrome new window.
    public static func plan(for app: AppsMenuThing.App, isRunning: Bool, chromeLocalState: Data? = nil) -> AppsMenuClickPlan {
        let choice = AppsMenuNewWindowApps.choice(for: app)
        guard choice != .openApp, isRunning, let entry = AppsMenuNewWindowApps.entry(for: app.bundleIdentifier),
              let request = entry.requests[choice]
        else { return .openApp }
        if case .newLaunch(let arguments) = request, entry.chromeLocalState != nil {
            return .request(.newLaunch(arguments: ChromeProfiles.newWindowArguments(base: arguments, localState: chromeLocalState)))
        }
        return .request(request)
    }
}

/// Chrome's profiles, from its `Local State` file (JSON): `profile.info_cache` holds one entry
/// per profile, by folder name ("Default", "Profile 1"), and `profile.last_used` names the one
/// used last.
///
/// With more than one profile and none named, `--new-window` shows Chrome's "Who's using
/// Chrome?" picker instead of a window (seen on a Mac with two profiles), so the profile used
/// last is named.
public enum ChromeProfiles {
    /// The arguments for a new window: `base`, and `--profile-directory=<profile>` when the file
    /// lists more than one profile. The profile is the one used last, else "Default" if there
    /// is one, else the first by name. With the file missing, unreadable, or one profile,
    /// `base` alone.
    public static func newWindowArguments(base: [String], localState: Data?) -> [String] {
        guard let profile = profileToName(localState: localState) else { return base }
        return base + ["--profile-directory=\(profile)"]
    }

    /// The profile folder to name, or nil when there is no need or no way to name one.
    public static func profileToName(localState: Data?) -> String? {
        guard let localState,
              let root = try? JSONSerialization.jsonObject(with: localState) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any],
              cache.count > 1
        else { return nil }
        if let last = (profile["last_used"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty,
           cache[last] != nil {
            return last
        }
        if cache["Default"] != nil { return "Default" }
        return cache.keys.sorted().first
    }
}
