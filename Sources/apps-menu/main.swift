import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI

// The Apps Menu: a small app inside Simpler Mac's bundle, kept in the Dock beside the Finder.
// Each click on its Dock icon opens or closes a panel of the things chosen in Simpler Mac's
// Settings. It is an LSUIElement app, so it has no menu bar and no window of its own, and the
// Dock shows no running dot under it.
//
// What the Dock sends, as a probe on macOS 27.2 found: a reopen event for every click while
// this app runs, but none for the click that launches it. So the panel opens on launch too.

/// The panel's window: borderless, floating above other windows, and able to take the
/// keyboard for its search field without making this app the active one.
final class AppsMenuWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppsMenuController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// This copy's build, read once at launch. An update can replace the files under a running
    /// copy, so it is not read again later.
    private let ownBuild = AppsMenuHelperBuild.identity(info: Bundle.main.infoDictionary)
    private let storage = AppsMenuStorage.standard
    private var panel: AppsMenuWindow?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    /// When the panel last closed because of a click or a focus change elsewhere. A Dock click
    /// on the icon closes it that way just before its reopen event arrives.
    private var closedForClickOutsideAt: Date?
    private var isClosing = false
    /// The app that was last in front other than this one, to hand the focus back to.
    private var previousApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(quitRequested(_:)),
            name: Notification.Name(AppsMenuHelperBuild.quitNotification), object: nil,
            suspensionBehavior: .deliverImmediately)
        // The launching click does not make this app active, so the app in front now is the
        // one the person was in. After that, each Dock click makes this app active, and the
        // notification says which app was in front just before.
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        showPanel()
    }

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app != NSRunningApplication.current
        else { return }
        previousApp = app
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        switch AppsMenuDockClick.action(
            isOpen: panel?.isVisible ?? false, closedForClickOutsideAt: closedForClickOutsideAt, now: Date()) {
        case .open: showPanel()
        case .close: closePanel(.dismissed)
        // The mouse-down on the Dock icon already closed the panel as a click outside, before
        // the Dock made this app active and sent this reopen. It is the second click, so the
        // focus goes back as for any dismissal.
        case .closedByThisClick: giveFocusBackIfNeeded(after: .dismissed)
        }
        return false
    }

    /// Simpler Mac asks a helper of another build to quit when it starts, and every helper to
    /// quit when the Apps Menu's switch is turned off.
    @objc private func quitRequested(_ notification: Notification) {
        let current = notification.object as? String ?? ""
        guard AppsMenuHelperBuild.shouldQuit(own: ownBuild, current: current) else { return }
        NSApp.terminate(nil)
    }

    private func showPanel() {
        // Read the list each time, so a change in Settings shows on the next click.
        let contents = storage.load()
        let view = AppsMenuPanelView(
            contents: contents, storage: storage,
            open: { [weak self] thing in
                AppsMenuOpener.open(thing)
                self?.closePanel(.opened)
            },
            close: { [weak self] in self?.closePanel(.dismissed) })
        let size = view.size

        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let edge = DockEdge(orientation: CFPreferencesCopyAppValue(
            "orientation" as CFString, AppsMenuDockTile.domain as CFString))
        let frame = AppsMenuPlacement.frame(
            panelSize: size, pointer: pointer, screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
            dockEdge: edge)

        let panel = panel ?? makePanel()
        // A new view each time, so the search starts empty and takes the focus again.
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: size)
        panel.contentView = hosting
        panel.setFrame(frame, display: true)
        if NSApp.isHidden { NSApp.unhide(nil) }
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        self.panel = panel
        closedForClickOutsideAt = nil
        watchClicksOutside()
        watchEscape()
    }

    private func makePanel() -> AppsMenuWindow {
        let panel = AppsMenuWindow(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = false
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        return panel
    }

    private func closePanel(_ reason: AppsMenuPanelClose) {
        // Ordering the panel out makes it resign key, which calls back in here.
        guard let panel, panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        stopWatchingClicks()
        stopWatchingEscape()
        panel.orderOut(nil)
        panel.contentView = nil
        switch reason {
        case .opened:
            break
        case .dismissed:
            giveFocusBackIfNeeded(after: .dismissed)
        case .clickOutside:
            closedForClickOutsideAt = Date()
            // A click on this app's own Dock icon lands here first, and the Dock makes this app
            // active after it. Look again once the Dock has had time to, in case its reopen
            // event does not come.
            DispatchQueue.main.asyncAfter(deadline: .now() + AppsMenuDockClick.sameClickWindow) { [weak self] in
                MainActor.assumeIsolated { self?.giveFocusBackIfNeeded(after: .clickOutside) }
            }
        }
    }

    /// Hands the focus back to the app that was in front, if this app is active with no panel
    /// open, as after a second click on the Dock icon or Escape. See `AppsMenuPanelClose`.
    private func giveFocusBackIfNeeded(after reason: AppsMenuPanelClose) {
        guard reason.givesFocusBack(isActive: NSApp.isActive, isPanelOpen: panel?.isVisible ?? false) else { return }
        if let previousApp, !previousApp.isTerminated {
            // Since macOS 14 an app is activated only when the active app lets it. This one is
            // active, so it yields first.
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        // If that did not take, hiding this app hands the focus to the next app in line.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated {
                guard NSApp.isActive, !(self?.panel?.isVisible ?? false) else { return }
                NSApp.hide(nil)
            }
        }
    }

    /// Escape closes the panel. It is caught as it arrives in this app, before the search field
    /// and the system's text input see it, since they can keep an Escape for themselves and
    /// leave the panel open. See `AppsMenuPanelKey`.
    private func watchEscape() {
        stopWatchingEscape()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let hasModifiers = !event.modifierFlags.intersection([.command, .option, .control]).isEmpty
            let windowNumber = event.windowNumber
            let closed = MainActor.assumeIsolated { () -> Bool in
                guard let self, let panel = self.panel, panel.isVisible,
                      windowNumber <= 0 || windowNumber == panel.windowNumber
                else { return false }
                let composing = (panel.firstResponder as? NSTextView)?.hasMarkedText() ?? false
                guard AppsMenuPanelKey.closesPanel(
                    keyCode: keyCode, hasCommandOptionOrControl: hasModifiers, isComposing: composing)
                else { return false }
                self.closePanel(.dismissed)
                return true
            }
            return closed ? nil : event
        }
    }

    private func stopWatchingEscape() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// A click anywhere else closes the panel. Watching mouse clicks in other apps needs no
    /// permission.
    private func watchClicksOutside() {
        stopWatchingClicks()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel(.clickOutside) }
        }
    }

    private func stopWatchingClicks() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        closePanel(.clickOutside)
    }
}

let application = NSApplication.shared
let controller = AppsMenuController()
application.delegate = controller
application.setActivationPolicy(.accessory)
application.run()
