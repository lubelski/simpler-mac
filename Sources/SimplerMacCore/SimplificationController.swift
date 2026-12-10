import Foundation
import Observation

/// Whether this app may use the Accessibility API, and the way to ask for it.
@MainActor
public protocol AccessibilityPermission: AnyObject {
    /// Whether access is allowed now. Cheap, so it can be read every second or two.
    func isTrusted() -> Bool
    /// Asks the system to show its request for access. Only ever called from a button the
    /// person presses, never at launch.
    func request()
}

/// Holds the simplifications, their switches, and the Accessibility state, and starts and
/// stops each simplification so that exactly the ones whose status is `.on` are running.
///
/// A switch the person never touched follows its simplification's `isOnByDefault`, so one
/// that starts on works as soon as access is allowed. Once flipped, the switches persist in
/// `UserDefaults` under `TweakEnabled.<id>`.
@MainActor
@Observable
public final class SimplificationController {
    public let simplifications: [any Simplification]
    /// Whether Accessibility access is allowed, as of the last `refreshPermission()`.
    public private(set) var isTrusted: Bool
    /// Whether the person has pressed the button that asks for access, this run.
    public private(set) var hasRequestedPermission = false
    private var enabled: [String: Bool]
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let permission: AccessibilityPermission

    /// The preference key for a simplification's switch. It keeps the word "Tweak", the app's
    /// earlier name for a simplification, because installed copies already saved their
    /// switches under it. Never change it.
    public static func enabledKey(for id: String) -> String { "TweakEnabled.\(id)" }

    public init(
        simplifications: [any Simplification], permission: AccessibilityPermission,
        defaults: UserDefaults = .standard
    ) {
        self.simplifications = simplifications
        self.permission = permission
        self.defaults = defaults
        isTrusted = permission.isTrusted()
        var enabled: [String: Bool] = [:]
        for simplification in simplifications {
            let id = simplification.info.id
            enabled[id] = defaults.object(forKey: Self.enabledKey(for: id)) as? Bool
                ?? simplification.info.isOnByDefault
        }
        self.enabled = enabled
    }

    /// The simplifications' names and sentences, in the order they are listed.
    public var infos: [SimplificationInfo] { simplifications.map(\.info) }

    /// Whether any simplification waits for Accessibility access. The menu says so when it
    /// does, and sends the person to Settings, System Access.
    public var needsPermission: Bool {
        infos.contains { status(of: $0.id) == .waitingForPermission }
    }

    /// Whether at least one simplification is on and working. The menu bar item shows its
    /// switch turned on when this is true, and turned off when nothing is working.
    public var isWorking: Bool {
        infos.contains { status(of: $0.id) == .on }
    }

    public func isEnabled(_ id: String) -> Bool { enabled[id] ?? false }

    public func status(of id: String) -> SimplificationStatus {
        guard let simplification = simplifications.first(where: { $0.info.id == id }) else { return .off }
        return SimplificationStatus.of(
            isEnabled: isEnabled(id), needsAccessibility: simplification.info.needsAccessibility,
            isTrusted: isTrusted)
    }

    /// Flips a simplification's switch, saves it, and starts or stops the simplification to
    /// match. Turning a switch from off to on tells the simplification first, before it
    /// starts, so it can do its one-time setup. Turning a switch from on to off also tells the
    /// simplification, after it stops, so it can put back a macOS setting it changed.
    public func setEnabled(_ id: String, _ on: Bool) {
        guard let simplification = simplifications.first(where: { $0.info.id == id }) else { return }
        let wasOn = isEnabled(id)
        enabled[id] = on
        defaults.set(on, forKey: Self.enabledKey(for: id))
        if !wasOn, on { simplification.switchedOn() }
        apply()
        if wasOn, !on { simplification.switchedOff() }
    }

    /// Reads the Accessibility state again and starts or stops simplifications to match. The
    /// app calls this at launch and on a timer, since the system sends no notice when access
    /// changes.
    public func refreshPermission() {
        let now = permission.isTrusted()
        if now != isTrusted { isTrusted = now }
        apply()
    }

    /// Shows the system's request for access. For the Allow button in Settings, System Access.
    public func requestPermission() {
        hasRequestedPermission = true
        permission.request()
        refreshPermission()
    }

    /// Stops every running simplification, for quitting.
    public func stopAll() {
        for simplification in simplifications where running.contains(simplification.info.id) {
            simplification.stop()
        }
        running.removeAll()
    }

    /// Starts each simplification that should run and is not running, and stops each that runs
    /// and should not.
    private func apply() {
        for simplification in simplifications {
            let id = simplification.info.id
            let shouldRun = status(of: id).runs
            if shouldRun, !running.contains(id) {
                running.insert(id)
                simplification.start()
            } else if !shouldRun, running.contains(id) {
                running.remove(id)
                simplification.stop()
            }
        }
    }

    /// The ids of the simplifications running now, for tests and Settings, Debugging.
    public var runningIDs: Set<String> { running }
}
