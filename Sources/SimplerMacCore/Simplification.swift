import Foundation

/// What a person reads about a simplification: its name, one plain sentence, a short
/// explanation, and, if it helps, a picture.
public struct SimplificationInfo: Sendable, Equatable, Identifiable {
    /// A stable identifier. The switch's preference key is made from it, so never change it
    /// once a simplification has shipped.
    public let id: String
    /// A short name, such as "Block full screen".
    public let name: String
    /// A word or two for the Settings sidebar, where a long name does not fit, such as
    /// "Desktop clicks" for "Keep windows put when you click the desktop". The name when not
    /// given.
    public let shortName: String
    /// The SF Symbol beside the short name in the Settings sidebar and at the top of the
    /// simplification's page.
    public let symbolName: String
    /// One sentence a person who is not technical understands.
    public let summary: String
    /// Two or three plain sentences: what used to happen, what happens now, and how to get
    /// the old behavior back.
    public let explanation: String
    /// A few words for the Settings sidebar, under the short name, while the switch is on and
    /// the simplification works, such as "Blocked" under "Full screen". They say what the Mac
    /// does now, so they read right with no "On" beside them.
    public let stateWhileOn: String
    /// A few words for the same place while the switch is off, such as "Not changed" under
    /// "Dock".
    public let stateWhileOff: String
    /// A drawing that shows the change, or nil when words are enough.
    public let picture: SimplificationPicture?
    /// Whether the simplification can only work once the person allows system access
    /// (Accessibility access, in System Settings).
    public let needsAccessibility: Bool
    /// Whether the switch is on before the person has ever touched it. Block full screen
    /// starts on. A simplification that changes a macOS setting starts off, so the app changes
    /// nothing the person did not choose.
    public let isOnByDefault: Bool

    public init(
        id: String, name: String, shortName: String? = nil, symbolName: String = "switch.2",
        summary: String, explanation: String, stateWhileOn: String, stateWhileOff: String,
        picture: SimplificationPicture? = nil, needsAccessibility: Bool, isOnByDefault: Bool
    ) {
        self.id = id
        self.name = name
        self.shortName = shortName ?? name
        self.symbolName = symbolName
        self.summary = summary
        self.explanation = explanation
        self.stateWhileOn = stateWhileOn
        self.stateWhileOff = stateWhileOff
        self.picture = picture
        self.needsAccessibility = needsAccessibility
        self.isOnByDefault = isOnByDefault
    }
}

extension SimplificationInfo {
    /// The words every simplification shows while it waits for system access.
    public static let waitingForPermissionState = "Waiting for permission"

    /// Where the simplification stands, in its own words, as the Settings sidebar shows it
    /// under the short name and its page shows it while it waits.
    public func stateText(for status: SimplificationStatus) -> String {
        switch status {
        case .on: stateWhileOn
        case .off: stateWhileOff
        case .waitingForPermission: Self.waitingForPermissionState
        }
    }
}

/// A drawing that shows what a simplification changes. The app draws each case in SwiftUI
/// (`SimplificationPictureView`), so renders show it. To add one, add a case here and its
/// drawing there.
public enum SimplificationPicture: String, Sendable, Equatable, CaseIterable {
    /// Before: a window fills the whole screen and hides everything else. Now: the green
    /// button makes the window bigger, and the menu bar and the Dock stay in view.
    case windowGrowsInsteadOfFullScreen
    /// Before: a click on the desktop picture swept every window to the edges of the screen.
    /// Now: the windows stay where they were.
    case windowsStayOnDesktopClick
    /// A screen with its four corners marked: before, each did something; now, none does.
    case cornersDoNothing

    /// What the picture shows, in words, for VoiceOver.
    public var description: String {
        switch self {
        case .windowGrowsInsteadOfFullScreen:
            "Before, a window covered the whole screen. Now the window grows from its old size to fill the space, and the menu bar and the Dock stay in view."
        case .windowsStayOnDesktopClick:
            "Before, a click on the desktop picture pushed every window to the edges of the screen. Now the windows stay where they were."
        case .cornersDoNothing:
            "Before, moving the pointer into a corner of the screen made something happen. Now the corners do nothing."
        }
    }
}

/// One change to how the Mac behaves, with an on and off switch.
///
/// Every simplification is this one kind of thing. The app lists them all the same way,
/// stores one switch per simplification, and starts and stops them through
/// `SimplificationController`. A simplification only does its work between `start()` and
/// `stop()`. To add one, write one type that conforms, and add it to the app's
/// `SimplificationRegistry`.
@MainActor
public protocol Simplification: AnyObject {
    /// The name and sentences, available without making the simplification, for lists and
    /// previews.
    static var info: SimplificationInfo { get }
    /// The same as `Self.info` by default. A requirement, so a stand-in that shows a
    /// different simplification's info per instance, as `--render-previews` does, is read
    /// through it.
    var info: SimplificationInfo { get }
    init(context: SimplificationContext)
    /// Begins the simplification's work. Called only while its switch is on and, if it needs
    /// it, system access is allowed. Called again after a `stop()`.
    func start()
    /// Ends the simplification's work and puts back anything it holds, such as an event tap.
    /// Also called when the app quits, so it must not undo a lasting change, such as a macOS
    /// setting: that waits for `switchedOff()`.
    func stop()
    /// Called after `stop()` when the person turns the switch off, and only then. A
    /// simplification that changed a macOS setting puts it back here. The default does
    /// nothing.
    func switchedOff()
    /// Called when the person turns the switch on, and only then: not at launch with the switch
    /// already on. It comes before `start()`. A simplification whose switch is its whole setup,
    /// such as the Apps Menu putting its icon in the Dock, does that setup here, so a relaunch
    /// does not do it again. The default does nothing.
    func switchedOn()
}

extension Simplification {
    public func switchedOff() {}
    public func switchedOn() {}
}

/// What the app hands every simplification when it makes one.
public struct SimplificationContext: Sendable {
    /// Notes something the simplification did, such as a full screen it blocked, for
    /// Settings, Debugging. Call it on the main actor.
    public let record: @MainActor @Sendable (String) -> Void
    /// Turns a simplification's switch off, as if the person had, given its id. For a
    /// simplification that hands a setting back to the person who changed it elsewhere. Call
    /// it on the main actor, outside `start()` and `stop()`.
    public let switchOff: @MainActor @Sendable (String) -> Void

    public init(
        record: @escaping @MainActor @Sendable (String) -> Void,
        switchOff: @escaping @MainActor @Sendable (String) -> Void = { _ in }
    ) {
        self.record = record
        self.switchOff = switchOff
    }

    /// A context that notes nothing, for previews and tests.
    public static let silent = SimplificationContext(record: { _ in })
}

extension Simplification {
    public var info: SimplificationInfo { Self.info }
}

/// Where a simplification stands, as the menu and Settings show it.
public enum SimplificationStatus: Sendable, Equatable {
    /// Its switch is off.
    case off
    /// Its switch is on, and it waits for system access before it can work.
    case waitingForPermission
    /// Its switch is on and it is working.
    case on

    public static func of(isEnabled: Bool, needsAccessibility: Bool, isTrusted: Bool) -> SimplificationStatus {
        guard isEnabled else { return .off }
        return needsAccessibility && !isTrusted ? .waitingForPermission : .on
    }

    /// Whether the simplification should be running.
    public var runs: Bool { self == .on }
}
