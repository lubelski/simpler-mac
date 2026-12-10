import CoreGraphics
import Foundation

// The decisions the Block full screen simplification makes, kept apart from event taps and the
// Accessibility API so they can be tested without a screen. The app's
// `BlockFullscreenSimplification` feeds these the events it sees and does what they say.

/// The modifier keys held during an event, in the app's own terms.
public struct Modifiers: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let shift = Modifiers(rawValue: 1 << 0)
    public static let control = Modifiers(rawValue: 1 << 1)
    public static let option = Modifiers(rawValue: 1 << 2)
    public static let command = Modifiers(rawValue: 1 << 3)
    /// The Globe key, which macOS also calls fn.
    public static let globe = Modifiers(rawValue: 1 << 4)

    /// Reads the modifiers out of a Quartz event's flags.
    public init(_ flags: CGEventFlags) {
        var modifiers: Modifiers = []
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskSecondaryFn) { modifiers.insert(.globe) }
        self = modifiers
    }
}

/// What the Accessibility API says is under the pointer when a mouse button goes down.
public struct ElementUnderPointer: Sendable, Equatable {
    public var role: String?
    public var subrole: String?
    /// The process that owns the element.
    public var processID: pid_t
    /// The actions the element offers, such as `AXPress` and `AXZoomWindow`.
    public var actions: [String]

    public init(role: String?, subrole: String?, processID: pid_t, actions: [String] = []) {
        self.role = role
        self.subrole = subrole
        self.processID = processID
        self.actions = actions
    }

    /// A window's green button while it would make the window full screen. AppKit gives the
    /// button this subrole only when the window can go full screen. Otherwise it is
    /// `AXZoomButton` and only zooms.
    public var isFullScreenButton: Bool {
        role == "AXButton" && subrole == "AXFullScreenButton"
    }

    /// Whether the button can zoom the window in place of full screen.
    public var canZoom: Bool { actions.contains("AXZoomWindow") }
}

/// A window on screen, as the window server lists it: the process that owns it and its frame
/// in Quartz coordinates, with the origin at the top left of the main screen, as events report
/// their location.
public struct ScreenWindow: Sendable, Equatable {
    public var processID: pid_t
    public var bounds: CGRect

    public init(processID: pid_t, bounds: CGRect) {
        self.processID = processID
        self.bounds = bounds
    }

    /// The processes that own a window under a point, whether it is in front or behind. Each
    /// frame is widened by a point on every side, so a click on the very edge of a window
    /// counts as on it whichever way the system rounds the location.
    public static func owners(at point: CGPoint, in windows: [ScreenWindow]) -> Set<pid_t> {
        Set(windows.lazy.filter { $0.bounds.insetBy(dx: -1, dy: -1).contains(point) }.map(\.processID))
    }
}

/// An input event, as much of it as the rules need.
public enum InputEvent: Sendable, Equatable {
    case leftMouseDown(Modifiers)
    case leftMouseUp
    case keyDown(keyCode: Int64, modifiers: Modifiers)
    case keyUp(keyCode: Int64)
}

/// What to do with an event.
public enum EventDecision: Sendable, Equatable {
    /// Let it through unchanged.
    case pass
    /// Drop it, so the app under it never sees it.
    case swallow
    /// Drop it and zoom the window instead, filling the screen's free area without
    /// leaving the desktop.
    case swallowAndZoom
}

/// Decides, event by event, which clicks and keys would put a window in full screen.
///
/// - A left click on a window's green full screen button is dropped and becomes a zoom. Its
///   mouse-up is dropped too, so the app never sees half a click. With Option held the green
///   button already zooms, so the click goes through. The zoom is the app's own, so a second
///   click puts the window back. This app resizes the window itself only when the app has no
///   zoom (`fillsScreenAfterZoom`).
/// - Control-Command-F and Globe-F, the system's full screen shortcuts, are dropped, along with
///   their key-ups and repeats. Globe-Control-F, which tiles a window to fill the screen, goes
///   through.
///
/// It keeps a little state between a press and its release, so use one per event stream.
public struct FullscreenEventFilter: Sendable {
    /// The F key's virtual key code, `kVK_ANSI_F`.
    public static let fKeyCode: Int64 = 3

    private var swallowingMouseUp = false
    private var swallowedKeyCodes: Set<Int64> = []
    /// The app's own process, whose windows are never blocked.
    private let ownProcessID: pid_t

    public init(ownProcessID: pid_t) {
        self.ownProcessID = ownProcessID
    }

    /// Whether a key press is one of the system's full screen shortcuts.
    public static func isFullScreenShortcut(keyCode: Int64, modifiers: Modifiers) -> Bool {
        guard keyCode == fKeyCode else { return false }
        // Only these exact combinations. With Shift or Option added, apps use the key for
        // other things.
        let held = modifiers
        // Control-Command-F, also with Globe, which some apps list as their own key.
        if held == [.control, .command] || held == [.control, .command, .globe] { return true }
        // Globe-F alone. Globe-Control-F tiles the window and is left alone.
        return held == [.globe]
    }

    /// The decision for one event. Both closures are called only for a left mouse-down.
    ///
    /// `windowOwners` gives the processes that own a window under the pointer, from the window
    /// server. When this app is one of them the click goes through and `element` is never
    /// called. `element` asks the Accessibility API what is under the pointer, and that question
    /// goes to the app whose window is there. When that app is this one, the system answers it
    /// inside this process on the calling thread, which runs this app's views off the main
    /// thread and crashes it. Clicks on this app's own windows are never blocked anyway.
    public mutating func decide(
        _ event: InputEvent, windowOwners: () -> Set<pid_t>, element: () -> ElementUnderPointer?
    ) -> EventDecision {
        switch event {
        case .leftMouseDown(let modifiers):
            swallowingMouseUp = false
            if modifiers.contains(.option) { return .pass }
            if windowOwners().contains(ownProcessID) { return .pass }
            guard let element = element(), element.processID != ownProcessID, element.isFullScreenButton else {
                return .pass
            }
            swallowingMouseUp = true
            return .swallowAndZoom
        case .leftMouseUp:
            if swallowingMouseUp {
                swallowingMouseUp = false
                return .swallow
            }
            return .pass
        case .keyDown(let keyCode, let modifiers):
            if Self.isFullScreenShortcut(keyCode: keyCode, modifiers: modifiers) {
                swallowedKeyCodes.insert(keyCode)
                return .swallow
            }
            return .pass
        case .keyUp(let keyCode):
            return swallowedKeyCodes.remove(keyCode) != nil ? .swallow : .pass
        }
    }

    /// How the app answered when asked to zoom a window from its green button (`AXZoomWindow`).
    public enum ZoomAnswer: Sendable, Equatable {
        /// It zoomed the window.
        case zoomed
        /// No answer in time. AppKit answers only once the zoom has finished, and its zoom
        /// slides for up to 0.35 seconds, longer than this app waits for an answer. So no answer
        /// usually means the window is zooming.
        case noAnswer
        /// The app said the button cannot zoom.
        case cannotZoom
        /// Any other error, such as the button having gone away.
        case failed
    }

    /// Whether to resize the window to fill the screen's free area after asking its green
    /// button to zoom, given how the app answered and whether the button listed the zoom among
    /// its actions when it was clicked.
    ///
    /// Only when the app has no zoom of its own. A zoom toggles: on a zoomed window it puts back
    /// the size from before. Filling the screen after the app has zoomed would undo that, so
    /// the window would shrink and then grow straight back. So a zoom that worked or went
    /// unanswered is left alone, even from a button that did not list it, since reading the
    /// list can fail too.
    public static func fillsScreenAfterZoom(answer: ZoomAnswer, buttonListedZoom: Bool) -> Bool {
        switch answer {
        case .zoomed, .noAnswer: false
        case .cannotZoom: true
        case .failed: !buttonListedZoom
        }
    }
}

/// What the Accessibility API says about a window, for the backstop that brings windows back
/// out of full screen.
public struct WindowFullscreenState: Sendable, Equatable {
    /// The window's `AXFullScreen` value, or nil when it has none. Only windows that can go
    /// full screen the standard way have one.
    public var isFullScreen: Bool?
    /// Whether `AXFullScreen` can be set.
    public var canSetFullScreen: Bool

    public init(isFullScreen: Bool?, canSetFullScreen: Bool) {
        self.isFullScreen = isFullScreen
        self.canSetFullScreen = canSetFullScreen
    }
}

/// The backstop's rules. Whatever got a window into full screen, a menu item, a shortcut an
/// app made up, or a button inside a web page, the backstop sees the window there and sets
/// `AXFullScreen` back to false.
public enum FullscreenRestorePolicy {
    public enum Decision: Sendable, Equatable {
        case leave
        case restore
    }

    public static func decide(_ state: WindowFullscreenState) -> Decision {
        state.isFullScreen == true && state.canSetFullScreen ? .restore : .leave
    }

    /// How long to wait before each look at a window after asking it to leave full screen.
    /// A window that is still sliding into full screen can ignore the request, so it is asked
    /// again after each wait until it is out or the waits run out.
    public static let checkDelays: [Duration] = [.milliseconds(700), .milliseconds(1500), .seconds(3)]

    public enum Next: Sendable, Equatable {
        /// The window is out of full screen.
        case done
        /// Ask again after this wait.
        case retry(after: Duration)
        /// Stop asking. The window would not leave.
        case giveUp
    }

    /// What to do after the check that follows attempt number `attempt` (counting from 0).
    public static func next(afterAttempt attempt: Int, stillFullScreen: Bool) -> Next {
        guard stillFullScreen else { return .done }
        let following = attempt + 1
        return following < checkDelays.count ? .retry(after: checkDelays[following]) : .giveUp
    }

    /// How long to leave an app alone after giving up on one of its windows. Without a pause,
    /// the timed look below would find the window again a second later and start over, again
    /// and again, each time adding a line to the activity log.
    public static let pauseAfterGivingUp: Duration = .seconds(30)

    /// Whether to look at an app again, given how long ago the backstop gave up on it, or nil
    /// when it has not.
    public static func mayTryAgain(sinceGivingUp elapsed: Duration?) -> Bool {
        guard let elapsed else { return true }
        return elapsed < .zero || elapsed >= pauseAfterGivingUp
    }

    // Notices alone were not enough: on a real screen, a window sent to full screen from the
    // View menu was never noticed, though setting its `AXFullScreen` to false brought it out.
    // The likely reason is that the Space change and the resize come before `AXFullScreen`
    // turns true, and no notice follows once it does. Whatever the reason, the backstop also
    // looks at the frontmost app's focused window on a timer: often for a short while after a
    // sign that a window may be on its way into full screen, and now and then the rest of the
    // time.

    /// How often to look at the focused window when nothing has happened lately.
    public static let restingInterval: Duration = .seconds(1)
    /// How often to look while a window may be on its way into full screen.
    public static let closeInterval: Duration = .milliseconds(250)
    /// How long to keep looking often after a sign: a Space change, an app coming to the front,
    /// or a window created, resized, or focused. Long enough for the slide into full screen.
    public static let closeWatchLength: Duration = .seconds(3)

    /// The wait before the next look at the focused window, given how long ago the last sign
    /// came, or nil when none has.
    public static func lookInterval(sinceSign elapsed: Duration?) -> Duration {
        guard let elapsed, elapsed >= .zero, elapsed < closeWatchLength else { return restingInterval }
        return closeInterval
    }

    /// Whether a new sign should cut short the wait under way. Only a resting wait is cut
    /// short: during a close watch the next look is soon anyway, and restarting it on every
    /// notice of a window being dragged to a new size would put it off until the drag ends.
    public static func signWakesWatch(sincePreviousSign elapsed: Duration?) -> Bool {
        lookInterval(sinceSign: elapsed) == restingInterval
    }
}

/// Geometry for zooming a window when its app offers no zoom of its own.
public enum ZoomGeometry {
    /// The frame, in the Accessibility API's coordinates (origin at the top left of the main
    /// screen, y pointing down), that fills a screen's visible area: the screen less the menu
    /// bar and the Dock. `visibleFrame` is in AppKit's coordinates (origin at the bottom left
    /// of the main screen, y pointing up), and `mainScreenHeight` is the main screen's height.
    public static func accessibilityFrame(visibleFrame: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: visibleFrame.minX,
            y: mainScreenHeight - visibleFrame.maxY,
            width: visibleFrame.width,
            height: visibleFrame.height)
    }

    /// The screen, of those given in AppKit's coordinates, that holds most of a window whose
    /// frame is in the Accessibility API's coordinates. Nil when it touches none.
    public static func screenIndex(
        holding windowFrame: CGRect, screenFrames: [CGRect], mainScreenHeight: CGFloat
    ) -> Int? {
        var best: (index: Int, area: CGFloat)?
        for (index, screen) in screenFrames.enumerated() {
            let flipped = accessibilityFrame(visibleFrame: screen, mainScreenHeight: mainScreenHeight)
            let overlap = flipped.intersection(windowFrame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) { best = (index, area) }
        }
        return best?.index
    }
}

extension SimplificationInfo {
    /// Block full screen's name and sentences. They live here, beside its rules, so tests can
    /// check its default.
    public static let blockFullscreen = SimplificationInfo(
        id: "block-fullscreen",
        name: "Block full screen",
        shortName: "Full screen",
        symbolName: "arrow.down.right.and.arrow.up.left",
        summary: "Stops windows from filling the whole screen by accident.",
        explanation: """
            Before, a click on a window’s green button could make that window cover the whole \
            screen and hide everything else, with no easy way back. Now the green button makes \
            the window as big as it can be, and the menu bar, the Dock, and your other windows \
            stay where they are. To have full screen back, turn this switch off.
            """,
        stateWhileOn: "Blocked",
        stateWhileOff: "Allowed",
        picture: .windowGrowsInsteadOfFullScreen,
        needsAccessibility: true,
        // On from the start: it is what the app was made for.
        isOnByDefault: true)
}
