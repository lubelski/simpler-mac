import AppKit
import AppsMenuKit
import SimplerMacCore
import Observation

/// Everything the scenes share: the simplifications and their switches, the activity log, and the
/// updater.
@MainActor
@Observable
final class AppModel {
    let simplifications: SimplificationController
    let log: ActivityLog
    let updater: AppUpdater
    /// The guided grant of system access, from Settings, System Access.
    let accessHelper: AccessHelper
    /// The things in the Apps Menu, as its page in Settings edits them.
    let appsMenu: AppsMenuLibrary
    @ObservationIgnored private var permissionTimer: Timer?

    init(simplifications: SimplificationController, log: ActivityLog, updater: AppUpdater, appsMenu: AppsMenuLibrary) {
        self.simplifications = simplifications
        self.log = log
        self.updater = updater
        self.appsMenu = appsMenu
        accessHelper = AccessHelper(controller: simplifications)
    }

    /// The running app: the real simplifications, Accessibility access, and preferences.
    static func live() -> AppModel {
        let log = ActivityLog()
        // A simplification can turn its own switch off, such as when the person changed its
        // setting in System Settings. The controller is made after the context, so the
        // context reaches it through this box.
        let box = ControllerBox()
        let context = SimplificationContext(
            record: { log.record($0) },
            switchOff: { box.controller?.setEnabled($0, false) })
        let controller = SimplificationController(
            simplifications: SimplificationRegistry.makeAll(context: context), permission: SystemAccessibilityPermission())
        box.controller = controller
        let model = AppModel(
            simplifications: controller, log: log, updater: AppUpdater(),
            appsMenu: AppsMenuLibrary(storage: .standard, fetchesPictures: true))
        model.begin()
        return model
    }

    /// Starts the simplifications whose switches are on, if access allows, and keeps reading the
    /// Accessibility state, since the system sends no notice when the person changes it.
    private func begin() {
        // An Apps Menu left running from another copy, such as the one this update replaced,
        // quits, so the next click on its Dock icon starts the one in this bundle.
        AppsMenuHelperProcess.askOtherBuildsToQuit()
        simplifications.refreshPermission()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.simplifications.refreshPermission() }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.accessHelper.cancel()
                self?.simplifications.stopAll()
            }
        }
    }
}

/// Holds the controller for the simplifications' context, which is made before it.
@MainActor
private final class ControllerBox: Sendable {
    weak var controller: SimplificationController?
}
