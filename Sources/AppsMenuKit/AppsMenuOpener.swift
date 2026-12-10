import AppKit
import SimplerMacCore

/// Opens a thing in the Apps Menu, and finds the apps behind it.
@MainActor
public enum AppsMenuOpener {
    public static let systemSettingsURL = URL(filePath: "/System/Applications/System Settings.app", directoryHint: .isDirectory)

    /// Opens the thing: an app, a web page in its own browser, or a page of System Settings.
    public static func open(_ thing: AppsMenuThing) {
        let workspace = NSWorkspace.shared
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        switch thing.kind {
        case .app(let app):
            guard let url = appURL(app) else { return }
            workspace.openApplication(at: url, configuration: configuration)
        case .webPage(let page):
            guard let address = URL(string: page.address) else { return }
            if let browser = appURL(bundleIdentifier: page.browserBundleIdentifier) {
                workspace.open([address], withApplicationAt: browser, configuration: configuration)
            } else {
                // The browser it was set to open in is gone. The default one is better than
                // nothing.
                workspace.open(address)
            }
        case .settingsPage(let page):
            if let address = page.address { workspace.open(address) }
        }
    }

    /// Where the app is now: where it was added, or, if it moved, wherever its bundle ID is.
    public static func appURL(_ app: AppsMenuThing.App) -> URL? {
        if FileManager.default.fileExists(atPath: app.path) {
            return URL(filePath: app.path, directoryHint: .isDirectory)
        }
        return app.bundleIdentifier.flatMap(appURL(bundleIdentifier:))
    }

    public static func appURL(bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    /// The apps that open web pages, the default browser first, each once.
    public static func browsers() -> [Browser] {
        guard let sample = URL(string: "https://example.com") else { return [] }
        let workspace = NSWorkspace.shared
        var urls = workspace.urlsForApplications(toOpen: sample)
        if let preferred = workspace.urlForApplication(toOpen: sample) {
            urls.removeAll { $0.standardizedFileURL == preferred.standardizedFileURL }
            urls.insert(preferred, at: 0)
        }
        var seen = Set<String>()
        return urls.compactMap { url in
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, seen.insert(id).inserted else {
                return nil
            }
            return Browser(bundleIdentifier: id, name: displayName(of: url))
        }
    }

    public struct Browser: Hashable, Identifiable, Sendable {
        public let bundleIdentifier: String
        public let name: String
        public var id: String { bundleIdentifier }

        public init(bundleIdentifier: String, name: String) {
            self.bundleIdentifier = bundleIdentifier
            self.name = name
        }
    }

    /// An app's name as the Finder shows it, without ".app".
    public nonisolated static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
