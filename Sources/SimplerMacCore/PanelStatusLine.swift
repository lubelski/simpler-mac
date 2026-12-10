import Foundation

/// The one line the menu bar panel shows about the simplifications: how many are on, and how
/// many more wait for the person's permission. The switches themselves are in Settings, since
/// they are set once and left alone.
public enum PanelStatusLine {
    /// The line for `on` simplifications working and `waiting` more whose switch is on but
    /// that wait for system access.
    public static func text(on: Int, waiting: Int) -> String {
        switch (on, waiting) {
        case (0, 0):
            "No simplifications are on."
        case (_, 0):
            "\(count(on)) \(isOrAre(on)) on."
        case (0, _):
            "\(count(waiting)) \(isOrAre(waiting)) waiting for your permission."
        default:
            "\(count(on)) \(isOrAre(on)) on, and \(waiting) more \(isOrAre(waiting)) waiting for your permission."
        }
    }

    private static func count(_ number: Int) -> String {
        number == 1 ? "1 simplification" : "\(number) simplifications"
    }

    private static func isOrAre(_ number: Int) -> String {
        number == 1 ? "is" : "are"
    }
}

extension SimplificationController {
    /// The menu bar panel's line about the simplifications. See `PanelStatusLine`.
    public var panelStatusLine: String {
        let statuses = infos.map { status(of: $0.id) }
        return PanelStatusLine.text(
            on: statuses.filter { $0 == .on }.count,
            waiting: statuses.filter { $0 == .waitingForPermission }.count)
    }
}
