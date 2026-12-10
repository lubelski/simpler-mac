import AppKit
import SimplerMacCore

/// Puts an Apps Menu in the Dock: one icon beside the Finder that opens a small panel of the
/// things chosen in Settings. The panel is the Apps Menu app inside this bundle
/// (`Contents/Helpers/Apps Menu.app`). The rules are in `SimplerMacCore` (`AppsMenuDockTile`,
/// `AppsMenuDockWatch`); this class does the system side.
///
/// The switch is the whole setup. Turning it on adds the icon to the Dock's kept apps and
/// restarts the Dock once. Turning it off takes the icon out, restarts the Dock once, and quits
/// the Apps Menu app if it runs. The Dock is written and restarted only then: never at launch,
/// never on a timer.
///
/// While the switch is on, a check every few seconds reads the Dock's list. If the icon is no
/// longer there, such as when the person dragged it out of an unlocked Dock, the person's own
/// change wins, as with the settings simplifications: the switch turns itself off, and the Dock
/// is not restarted for it. A launch with the switch on and the icon gone does the same, so
/// Simpler Mac never restarts the Dock unasked.
///
/// "Keep the Dock as it is" locks the Dock with three other keys of `com.apple.dock`
/// (`contents-immutable`, `size-immutable`, `position-immutable`) and watches only those. This
/// one writes only `persistent-apps`, which the Dock accepts with the lock on, and never reads
/// or writes the locks, so the two do not see each other's changes. When both restart the
/// Dock at once, `DockRestarter` restarts it once.
@MainActor
final class AppsMenuSimplification: Simplification {
    static let info = AppsMenu.info

    private let context: SimplificationContext
    private let setup = AppsMenuDockSetup(store: SystemDockAppsStore())
    private var watch = AppsMenuDockWatch()
    private var timer: Timer?

    init(context: SimplificationContext) {
        self.context = context
    }

    /// The Apps Menu app inside this copy of Simpler Mac, or nil when there is none, as in a
    /// build run with `swift run`.
    static var helperURL: URL? {
        let url = Bundle.main.bundleURL.appending(path: AppsMenu.helperPathInBundle, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func switchedOn() {
        guard let helper = Self.helperURL else {
            context.record("Could not put the Apps Menu in the Dock: this copy of Simpler Mac has no Apps Menu inside it.")
            handBack()
            return
        }
        if setup.add(helperURL: helper) {
            context.record("Put the Apps Menu in the Dock.")
            DockRestarter.shared.restartSoon()
        }
    }

    func start() {
        watch = AppsMenuDockWatch()
        let timer = Timer(timeInterval: AppsMenuDockWatch.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = AppsMenuDockWatch.checkInterval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func switchedOff() {
        if setup.remove() {
            context.record("Took the Apps Menu out of the Dock.")
            DockRestarter.shared.restartSoon()
        }
        AppsMenuHelperProcess.quitAll()
    }

    private func check() {
        guard watch.record(isInDock: setup.isInDock()) else { return }
        context.record("The Apps Menu is no longer in the Dock, so its switch is now off.")
        handBack()
    }

    /// Turns the switch off, which quits the Apps Menu app and changes nothing in the Dock,
    /// since the icon is not there. Not from inside the controller's own call.
    private func handBack() {
        stop()
        let id = Self.info.id
        let switchOff = context.switchOff
        DispatchQueue.main.async {
            MainActor.assumeIsolated { switchOff(id) }
        }
    }
}

/// The Dock's kept apps, `persistent-apps` in `com.apple.dock`, through `CFPreferences`. Reads
/// synchronize first, so they see what the Dock wrote. A missing key reads as nil, never as an
/// empty list, so the Dock's apps are never written over with only the Apps Menu.
@MainActor
final class SystemDockAppsStore: DockAppsStore {
    private let domain = AppsMenuDockTile.domain as CFString
    private let key = AppsMenuDockTile.key as CFString

    func readApps() -> [Any]? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [Any]
    }

    func writeApps(_ apps: [Any]) {
        CFPreferencesSetAppValue(key, apps as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
    }
}

/// Asks the Apps Menu app to quit, through a distributed notification it listens for. See
/// `AppsMenuHelperBuild`.
@MainActor
enum AppsMenuHelperProcess {
    /// At launch: a helper of another build, such as one left running through an update, quits,
    /// so the next click starts the one in this bundle.
    static func askOtherBuildsToQuit() {
        post(AppsMenuHelperBuild.identity(info: Bundle.main.infoDictionary))
    }

    /// When the switch is turned off: every running helper quits.
    static func quitAll() {
        post("")
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: AppsMenu.helperBundleIdentifier) {
            app.terminate()
        }
    }

    private static func post(_ build: String) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(AppsMenuHelperBuild.quitNotification), object: build, userInfo: nil,
            deliverImmediately: true)
    }
}
