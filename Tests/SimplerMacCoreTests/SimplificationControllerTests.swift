import Foundation
import Testing
@testable import SimplerMacCore

@MainActor
private final class StandInPermission: AccessibilityPermission {
    var trusted: Bool
    var requests = 0
    init(trusted: Bool) { self.trusted = trusted }
    func isTrusted() -> Bool { trusted }
    func request() { requests += 1 }
}

/// Counts its starts and stops.
@MainActor
private final class CountingSimplification: Simplification {
    static let info = SimplificationInfo(
        id: "counting", name: "Counting", summary: "Counts.", explanation: "It counts.", stateWhileOn: "Counting",
        stateWhileOff: "Not counting", needsAccessibility: true,
        isOnByDefault: true)
    var starts = 0
    var stops = 0
    init(context: SimplificationContext) {}
    func start() { starts += 1 }
    func stop() { stops += 1 }
}

@MainActor
private final class NoPermissionSimplification: Simplification {
    static let info = SimplificationInfo(
        id: "plain", name: "Plain", summary: "Needs nothing.", explanation: "It needs nothing.",
        stateWhileOn: "Working", stateWhileOff: "Not changed", needsAccessibility: false, isOnByDefault: true)
    var starts = 0
    init(context: SimplificationContext) {}
    func start() { starts += 1 }
    func stop() {}
}

/// Starts off until the person turns it on, like a simplification that changes a macOS setting.
@MainActor
private final class OffByDefaultSimplification: Simplification {
    static let info = SimplificationInfo(
        id: "off-at-first", name: "Off at first", summary: "Waits to be chosen.",
        explanation: "It starts off.", stateWhileOn: "Chosen", stateWhileOff: "Not chosen",
        needsAccessibility: true, isOnByDefault: false)
    var starts = 0
    init(context: SimplificationContext) {}
    func start() { starts += 1 }
    func stop() {}
}

/// Notes the order of everything the controller tells it.
@MainActor
private final class RecordingSimplification: Simplification {
    static let info = SimplificationInfo(
        id: "recording", name: "Recording", summary: "Records.", explanation: "It records.",
        stateWhileOn: "On", stateWhileOff: "Off", needsAccessibility: false, isOnByDefault: false)
    var calls: [String] = []
    init(context: SimplificationContext) {}
    func start() { calls.append("start") }
    func stop() { calls.append("stop") }
    func switchedOn() { calls.append("switchedOn") }
    func switchedOff() { calls.append("switchedOff") }
}

@MainActor
@Suite struct SimplificationControllerTests {
    private func freshDefaults() -> UserDefaults {
        let name = "dev.lubelski.simpler-mac.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func statusFollowsTheSwitchAndThePermission() {
        #expect(SimplificationStatus.of(isEnabled: false, needsAccessibility: true, isTrusted: true) == .off)
        #expect(SimplificationStatus.of(isEnabled: true, needsAccessibility: true, isTrusted: false) == .waitingForPermission)
        #expect(SimplificationStatus.of(isEnabled: true, needsAccessibility: true, isTrusted: true) == .on)
        #expect(SimplificationStatus.of(isEnabled: true, needsAccessibility: false, isTrusted: false) == .on)
    }

    @Test func aSimplificationIsOnByDefaultAndStartsOnceAccessIsAllowed() {
        let permission = StandInPermission(trusted: false)
        let simplification = CountingSimplification(context: .silent)
        let controller = SimplificationController(simplifications: [simplification], permission: permission, defaults: freshDefaults())
        controller.refreshPermission()
        #expect(controller.isEnabled("counting"))
        #expect(controller.status(of: "counting") == .waitingForPermission)
        #expect(controller.needsPermission)
        #expect(!controller.isWorking)
        #expect(simplification.starts == 0)

        permission.trusted = true
        controller.refreshPermission()
        #expect(controller.status(of: "counting") == .on)
        #expect(!controller.needsPermission)
        #expect(controller.isWorking)
        #expect(simplification.starts == 1)
        // Reading the permission again does not start it twice.
        controller.refreshPermission()
        #expect(simplification.starts == 1)
        #expect(controller.runningIDs == ["counting"])
    }

    @Test func losingAccessStopsTheSimplificationAndGettingItBackRestartsIt() {
        let permission = StandInPermission(trusted: true)
        let simplification = CountingSimplification(context: .silent)
        let controller = SimplificationController(simplifications: [simplification], permission: permission, defaults: freshDefaults())
        controller.refreshPermission()
        permission.trusted = false
        controller.refreshPermission()
        #expect(simplification.stops == 1)
        #expect(controller.status(of: "counting") == .waitingForPermission)
        permission.trusted = true
        controller.refreshPermission()
        #expect(simplification.starts == 2)
    }

    @Test func theSwitchStartsAndStopsTheSimplificationAndPersists() {
        let defaults = freshDefaults()
        let permission = StandInPermission(trusted: true)
        let simplification = CountingSimplification(context: .silent)
        let controller = SimplificationController(simplifications: [simplification], permission: permission, defaults: defaults)
        controller.refreshPermission()
        controller.setEnabled("counting", false)
        #expect(simplification.stops == 1)
        #expect(controller.status(of: "counting") == .off)
        #expect(!controller.isWorking)
        #expect(defaults.object(forKey: SimplificationController.enabledKey(for: "counting")) as? Bool == false)

        // The next launch reads the switch back, off, and starts nothing.
        let next = CountingSimplification(context: .silent)
        let relaunched = SimplificationController(simplifications: [next], permission: permission, defaults: defaults)
        relaunched.refreshPermission()
        #expect(!relaunched.isEnabled("counting"))
        #expect(next.starts == 0)

        relaunched.setEnabled("counting", true)
        #expect(next.starts == 1)
    }

    @Test func anOffSimplificationDoesNotWaitForPermission() {
        let controller = SimplificationController(
            simplifications: [CountingSimplification(context: .silent)], permission: StandInPermission(trusted: false), defaults: freshDefaults())
        controller.setEnabled("counting", false)
        #expect(!controller.needsPermission)
    }

    @Test func aSimplificationThatNeedsNoAccessRunsWithout() {
        let simplification = NoPermissionSimplification(context: .silent)
        let controller = SimplificationController(simplifications: [simplification], permission: StandInPermission(trusted: false), defaults: freshDefaults())
        controller.refreshPermission()
        #expect(simplification.starts == 1)
        #expect(!controller.needsPermission)
    }

    @Test func askingForAccessGoesThroughThePermission() {
        let permission = StandInPermission(trusted: false)
        let controller = SimplificationController(simplifications: [CountingSimplification(context: .silent)], permission: permission, defaults: freshDefaults())
        #expect(!controller.hasRequestedPermission)
        controller.requestPermission()
        #expect(permission.requests == 1)
        #expect(controller.hasRequestedPermission)
    }

    /// Installed copies saved their switches under the app's earlier word for a
    /// simplification. The key must not follow the rename.
    @Test func theSwitchKeyKeepsItsShippedName() {
        #expect(SimplificationController.enabledKey(for: "block-fullscreen") == "TweakEnabled.block-fullscreen")
    }

    /// A switch nobody touched follows the simplification's own default: one on, one off.
    @Test func eachSwitchStartsAtItsOwnDefault() {
        let on = CountingSimplification(context: .silent)
        let off = OffByDefaultSimplification(context: .silent)
        let defaults = freshDefaults()
        let controller = SimplificationController(
            simplifications: [on, off], permission: StandInPermission(trusted: true), defaults: defaults)
        controller.refreshPermission()
        #expect(controller.isEnabled("counting"))
        #expect(!controller.isEnabled("off-at-first"))
        #expect(controller.status(of: "off-at-first") == .off)
        #expect(on.starts == 1)
        #expect(off.starts == 0)
        // Nothing is saved until the person flips a switch.
        #expect(defaults.object(forKey: SimplificationController.enabledKey(for: "off-at-first")) == nil)

        // Once turned on, it stays on across launches.
        controller.setEnabled("off-at-first", true)
        #expect(off.starts == 1)
        let relaunched = SimplificationController(
            simplifications: [OffByDefaultSimplification(context: .silent)],
            permission: StandInPermission(trusted: true), defaults: defaults)
        #expect(relaunched.isEnabled("off-at-first"))
    }

    /// Block full screen is what the app was made for, so it starts on.
    @Test func blockFullScreenStartsOn() {
        #expect(SimplificationInfo.blockFullscreen.isOnByDefault)
        #expect(SimplificationInfo.blockFullscreen.id == "block-fullscreen")
    }

    /// One that starts off does not ask for system access until the person turns it on.
    @Test func anOffByDefaultSimplificationDoesNotAskForAccess() {
        let controller = SimplificationController(
            simplifications: [OffByDefaultSimplification(context: .silent)],
            permission: StandInPermission(trusted: false), defaults: freshDefaults())
        #expect(!controller.needsPermission)
        #expect(!controller.isWorking)
    }

    @Test func stopAllStopsWhatRuns() {
        let simplification = CountingSimplification(context: .silent)
        let controller = SimplificationController(simplifications: [simplification], permission: StandInPermission(trusted: true), defaults: freshDefaults())
        controller.refreshPermission()
        controller.stopAll()
        #expect(simplification.stops == 1)
        #expect(controller.runningIDs.isEmpty)
    }

    @Test func thePanelLineCountsWhatIsOnAndWhatWaits() {
        #expect(PanelStatusLine.text(on: 0, waiting: 0) == "No simplifications are on.")
        #expect(PanelStatusLine.text(on: 1, waiting: 0) == "1 simplification is on.")
        #expect(PanelStatusLine.text(on: 4, waiting: 0) == "4 simplifications are on.")
        #expect(PanelStatusLine.text(on: 0, waiting: 1) == "1 simplification is waiting for your permission.")
        #expect(PanelStatusLine.text(on: 0, waiting: 2) == "2 simplifications are waiting for your permission.")
        #expect(PanelStatusLine.text(on: 2, waiting: 1)
            == "2 simplifications are on, and 1 more is waiting for your permission.")
        #expect(PanelStatusLine.text(on: 1, waiting: 2)
            == "1 simplification is on, and 2 more are waiting for your permission.")
    }

    @Test func theControllerCountsForThePanelLine() {
        let permission = StandInPermission(trusted: false)
        let controller = SimplificationController(
            simplifications: [
                CountingSimplification(context: .silent), NoPermissionSimplification(context: .silent),
                OffByDefaultSimplification(context: .silent),
            ],
            permission: permission, defaults: freshDefaults())
        #expect(controller.panelStatusLine == "1 simplification is on, and 1 more is waiting for your permission.")
        permission.trusted = true
        controller.refreshPermission()
        #expect(controller.panelStatusLine == "2 simplifications are on.")
        controller.setEnabled("counting", false)
        controller.setEnabled("plain", false)
        #expect(controller.panelStatusLine == "No simplifications are on.")
    }

    /// The Apps Menu's switch is its whole setup: it puts the icon in the Dock when the person
    /// turns it on, and never at launch.
    @Test func switchedOnComesOnlyFromAFlipAndBeforeStart() {
        let defaults = freshDefaults()
        let simplification = RecordingSimplification(context: .silent)
        let controller = SimplificationController(
            simplifications: [simplification], permission: StandInPermission(trusted: true), defaults: defaults)
        controller.refreshPermission()
        #expect(simplification.calls.isEmpty)
        controller.setEnabled("recording", true)
        #expect(simplification.calls == ["switchedOn", "start"])
        // Turning on what is already on tells it nothing new.
        controller.setEnabled("recording", true)
        #expect(simplification.calls == ["switchedOn", "start"])
        controller.setEnabled("recording", false)
        #expect(simplification.calls == ["switchedOn", "start", "stop", "switchedOff"])

        // A launch with the switch already on starts it, without switchedOn.
        controller.setEnabled("recording", true)
        let next = RecordingSimplification(context: .silent)
        let relaunched = SimplificationController(
            simplifications: [next], permission: StandInPermission(trusted: true), defaults: defaults)
        relaunched.refreshPermission()
        #expect(next.calls == ["start"])
    }

    @Test func unknownIDsAreIgnored() {
        let controller = SimplificationController(
            simplifications: [CountingSimplification(context: .silent)], permission: StandInPermission(trusted: true), defaults: freshDefaults())
        controller.setEnabled("nope", false)
        #expect(controller.status(of: "nope") == .off)
    }

    @Test func theActivityLogKeepsTheNewestFirstUpToItsLimit() {
        let log = ActivityLog(limit: 3)
        for n in 1...5 { log.record("entry \(n)") }
        #expect(log.entries.map(\.text) == ["entry 5", "entry 4", "entry 3"])
        #expect(Set(log.entries.map(\.id)).count == 3)
    }

    @Test func signingIsDescribedInWords() {
        #expect(BuildInfo.describeSigning(isSigned: false, isAdHoc: false, teamID: nil).hasPrefix("Not signed"))
        #expect(BuildInfo.describeSigning(isSigned: true, isAdHoc: true, teamID: nil) == "Signed ad hoc")
        #expect(BuildInfo.describeSigning(isSigned: true, isAdHoc: false, teamID: "TEAM123456").contains("TEAM123456"))
    }

    @Test func onlyAReleaseBuildHasAFeed() {
        #expect(!AppUpdates.hasFeed(nil))
        #expect(!AppUpdates.hasFeed(["SUFeedURL": "https://example.com/appcast.xml"]))
        #expect(!AppUpdates.hasFeed(["SUFeedURL": "", "SUPublicEDKey": "key"]))
        #expect(AppUpdates.hasFeed(["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"]))
    }
}
