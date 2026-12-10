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
    /// When the panel last closed because of a click or a focus change elsewhere. A Dock click
    /// on the icon closes it that way just before its reopen event arrives.
    private var closedForClickOutsideAt: Date?
    private var isClosing = false

    private enum CloseReason {
        /// A thing was opened. It takes the focus itself.
        case opened
        /// Escape, or a second click on the Dock icon: give the focus back.
        case dismissed
        /// A click elsewhere, or another window took the focus.
        case clickOutside
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(quitRequested(_:)),
            name: Notification.Name(AppsMenuHelperBuild.quitNotification), object: nil,
            suspensionBehavior: .deliverImmediately)
        showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        switch AppsMenuDockClick.action(
            isOpen: panel?.isVisible ?? false, closedForClickOutsideAt: closedForClickOutsideAt, now: Date()) {
        case .open: showPanel()
        case .close: closePanel(.dismissed)
        case .nothing: break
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

    private func closePanel(_ reason: CloseReason) {
        // Ordering the panel out makes it resign key, which calls back in here.
        guard let panel, panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        stopWatchingClicks()
        panel.orderOut(nil)
        panel.contentView = nil
        switch reason {
        case .opened:
            break
        case .dismissed:
            // A Dock click made this app the active one. Hand the focus back to the app the
            // person was in.
            if NSApp.isActive { NSApp.hide(nil) }
        case .clickOutside:
            closedForClickOutsideAt = Date()
        }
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
