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
            openApp(app, at: url)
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

    /// Opens an app as its click choice says (`AppsMenuClickPlan`): a new window or tab when one
    /// is chosen and the app is running, else the app itself. A request that fails falls back
    /// to opening the app, so a click always opens something.
    static func openApp(_ app: AppsMenuThing.App, at url: URL) {
        let running = app.bundleIdentifier.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).first { !$0.isTerminated }
        }
        var localState: Data?
        if AppsMenuNewWindowApps.choice(for: app) == .newWindow,
           let file = AppsMenuNewWindowApps.entry(for: app.bundleIdentifier)?.chromeLocalState {
            localState = FileManager.default.contents(atPath: NSHomeDirectory() + "/" + file)
        }
        switch AppsMenuClickPlan.plan(for: app, isRunning: running != nil, chromeLocalState: localState) {
        case .openApp:
            openPlainly(at: url)
        case .request(let request):
            perform(request, appAt: url, running: running)
        }
    }

    /// Opens the app the plain way: launched, or brought forward when it is running.
    private static func openPlainly(at url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func perform(_ request: AppsMenuNewWindowRequest, appAt url: URL, running: NSRunningApplication?) {
        let workspace = NSWorkspace.shared
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let fallBack: @Sendable (Error?) -> Void = { error in
            guard error != nil else { return }
            Task { @MainActor in openPlainly(at: url) }
        }
        switch request {
        case .openAddress(let address):
            guard let address = URL(string: address) else { return openPlainly(at: url) }
            workspace.open([address], withApplicationAt: url, configuration: configuration) { _, error in fallBack(error) }
        case .newLaunch(let arguments):
            configuration.arguments = arguments
            configuration.createsNewApplicationInstance = true
            workspace.openApplication(at: url, configuration: configuration) { _, error in
                fallBack(error)
                // The new instance hands the arguments to the running one and quits; bring the
                // running one forward with its new window.
                if error == nil { Task { @MainActor in running?.activate() } }
            }
        case .service(let name):
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("dev.lubelski.simpler-mac.apps-menu.service.\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            pasteboard.declareTypes([.string], owner: nil)
            guard pasteboard.setString(NSHomeDirectory(), forType: .string), NSPerformService(name, pasteboard) else {
                return openPlainly(at: url)
            }
            running?.activate()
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
