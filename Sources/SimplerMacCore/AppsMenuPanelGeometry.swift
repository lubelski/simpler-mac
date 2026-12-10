import CoreGraphics
import Foundation

/// The edge of the screen the Dock sits on, from the Dock's `orientation` preference.
public enum DockEdge: String, Sendable, CaseIterable {
    case bottom, left, right

    /// The edge a value of `com.apple.dock` `orientation` names. Bottom when it is not set,
    /// which is how macOS leaves it until the Dock is moved.
    public init(orientation: Any?) {
        self = (orientation as? String).flatMap { DockEdge(rawValue: $0.lowercased()) } ?? .bottom
    }
}

/// The panel's size: it holds every thing in the menu, up to a few rows, and keeps that size
/// while the search filters, so the panel does not jump while the person types.
public enum AppsMenuPanelSize {
    public static let gridColumns = 4
    /// Each thing's cell in the grid. Wide enough for a name such as "Google Chrome" (88 points
    /// at the 12-point label size) on one line, with room between the icons, and tall enough
    /// for the icon and two lines of name in every cell, so the icons in a row line up whether
    /// a name takes one line or two. See `AppsMenuGridName`.
    public static let gridTile = CGSize(width: 112, height: 126)
    /// The icon in the grid.
    public static let gridIcon: CGFloat = 72
    /// The room a name has under its icon: the cell, less its 2-point inset on each side and
    /// the label's 4-point padding on each side.
    public static var gridLabelWidth: CGFloat { gridTile.width - 4 - 8 }
    /// Rows the grid shows before it scrolls.
    public static let gridMaxRows = 5
    public static let listWidth: CGFloat = 280
    public static let listRowHeight: CGFloat = 34
    /// Rows the list shows before it scrolls.
    public static let listMaxRows = 12
    /// Space around the content, and the search field's band at the top.
    public static let padding: CGFloat = 12
    public static let searchBand: CGFloat = 40
    /// The panel with nothing in the menu: one line of words, no search field.
    public static let empty = CGSize(width: 320, height: 76)

    /// A section's heading, small and grey, above its things.
    public static let headingHeight: CGFloat = 26

    /// The panel's size for `count` things shown in `layout`, with no sections.
    public static func size(count: Int, layout: AppsMenuLayout) -> CGSize {
        size(groupSizes: count > 0 ? [count] : [], headings: 0, layout: layout)
    }

    /// The panel's size for the menu as it is, sections and all.
    public static func size(for contents: AppsMenuContents) -> CGSize {
        let groups = AppsMenuSections.groups(contents)
        return size(
            groupSizes: groups.map(\.things.count), headings: groups.filter { $0.title != nil }.count,
            layout: contents.layout)
    }

    /// The panel's size for groups of things, `headings` of them under a heading. The content
    /// grows to a few rows' worth, then scrolls.
    public static func size(groupSizes: [Int], headings: Int, layout: AppsMenuLayout) -> CGSize {
        guard groupSizes.reduce(0, +) > 0 else { return empty }
        let headingsHeight = headingHeight * CGFloat(headings)
        switch layout {
        case .grid:
            let rows = AppsMenuHighlight.gridRows(groupSizes: groupSizes).count
            let content = min(gridTile.height * CGFloat(rows) + headingsHeight, gridTile.height * CGFloat(gridMaxRows))
            return CGSize(
                width: gridTile.width * CGFloat(gridColumns) + padding * 2,
                height: padding + searchBand + content + padding)
        case .list:
            let rows = groupSizes.reduce(0, +)
            let content = min(listRowHeight * CGFloat(rows) + headingsHeight, listRowHeight * CGFloat(listMaxRows))
            return CGSize(width: listWidth, height: padding + searchBand + content + padding)
        }
    }
}

/// Where the panel opens: beside the Dock icon that was clicked.
///
/// The Dock tells the helper nothing about where its icon is, but the pointer is on it when the
/// click arrives. So the panel is centered on the pointer along the Dock, and sits a little way
/// out from the Dock, clear of the name the Dock shows over the icon. When the pointer is not
/// near the Dock, as when the helper was opened some other way, the panel opens in the middle
/// of the screen the pointer is on.
///
/// All rectangles are in AppKit's screen coordinates, y up.
public enum AppsMenuPlacement {
    /// The gap between the Dock and the panel. It clears the Dock's name tooltip, which drew
    /// over a panel 8 points above the Dock.
    public static let gapFromDock: CGFloat = 30
    /// The panel keeps at least this far from the edges of the visible area.
    public static let margin: CGFloat = 8
    /// How far beyond the Dock's own thickness the pointer can be and still count as on it.
    public static let reach: CGFloat = 24
    /// The Dock's thickness to assume when the screen leaves it no room, as when it hides
    /// itself until the pointer comes near.
    public static let hiddenDockThickness: CGFloat = 80

    /// The panel's frame.
    public static func frame(
        panelSize size: CGSize, pointer: CGPoint, screenFrame screen: CGRect, visibleFrame visible: CGRect,
        dockEdge edge: DockEdge
    ) -> CGRect {
        let thickness = dockThickness(edge: edge, screenFrame: screen, visibleFrame: visible)
        guard isNearDock(pointer: pointer, edge: edge, thickness: thickness, screenFrame: screen) else {
            return CGRect(
                x: clamp(visible.midX - size.width / 2, visible.minX + margin, visible.maxX - margin - size.width),
                y: clamp(visible.midY - size.height / 2, visible.minY + margin, visible.maxY - margin - size.height),
                width: size.width, height: size.height)
        }
        switch edge {
        case .bottom:
            return CGRect(
                x: clamp(pointer.x - size.width / 2, visible.minX + margin, visible.maxX - margin - size.width),
                y: clamp(screen.minY + thickness + gapFromDock, visible.minY + margin, visible.maxY - margin - size.height),
                width: size.width, height: size.height)
        case .left:
            return CGRect(
                x: clamp(screen.minX + thickness + gapFromDock, visible.minX + margin, visible.maxX - margin - size.width),
                y: clamp(pointer.y - size.height / 2, visible.minY + margin, visible.maxY - margin - size.height),
                width: size.width, height: size.height)
        case .right:
            return CGRect(
                x: clamp(screen.maxX - thickness - gapFromDock - size.width, visible.minX + margin,
                         visible.maxX - margin - size.width),
                y: clamp(pointer.y - size.height / 2, visible.minY + margin, visible.maxY - margin - size.height),
                width: size.width, height: size.height)
        }
    }

    /// How much of the screen's edge the Dock takes: the gap between the screen and its
    /// visible area on the Dock's side, or `hiddenDockThickness` when there is almost none.
    public static func dockThickness(edge: DockEdge, screenFrame screen: CGRect, visibleFrame visible: CGRect) -> CGFloat {
        let gap: CGFloat = switch edge {
        case .bottom: visible.minY - screen.minY
        case .left: visible.minX - screen.minX
        case .right: screen.maxX - visible.maxX
        }
        return gap < 20 ? hiddenDockThickness : gap
    }

    /// Whether the pointer is over the Dock, or just beyond it.
    public static func isNearDock(pointer: CGPoint, edge: DockEdge, thickness: CGFloat, screenFrame screen: CGRect) -> Bool {
        guard screen.insetBy(dx: -1, dy: -1).contains(pointer) else { return false }
        let distance: CGFloat = switch edge {
        case .bottom: pointer.y - screen.minY
        case .left: pointer.x - screen.minX
        case .right: screen.maxX - pointer.x
        }
        return distance <= thickness + reach
    }

    /// `value` kept between `low` and `high`. When the range is empty, as for a panel bigger
    /// than the room, `low`, so the panel's start stays on screen.
    static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        guard high >= low else { return low }
        return min(max(value, low), high)
    }
}

/// What a click on the Dock icon does to the panel.
///
/// A click on the icon while the panel is open is the second click that closes it. But that
/// same click is also a click outside the panel, which closes the panel a moment before the
/// Dock's reopen event arrives. Without this rule, the reopen would open it again.
public enum AppsMenuDockClick {
    public enum Action: Equatable, Sendable {
        case open
        case close
        /// The panel just closed for this same click, as a click outside. Leave it closed, and
        /// give the focus back, since the Dock made the Apps Menu the active app for the click.
        case closedByThisClick
    }

    /// How soon after a close for a click outside a reopen counts as the same click.
    public static let sameClickWindow: TimeInterval = 0.6

    public static func action(isOpen: Bool, closedForClickOutsideAt: Date?, now: Date) -> Action {
        if isOpen { return .close }
        if let closed = closedForClickOutsideAt, now.timeIntervalSince(closed) >= 0,
           now.timeIntervalSince(closed) < sameClickWindow {
            return .closedByThisClick
        }
        return .open
    }
}

/// Why the panel closed, and what that means for the keyboard focus.
///
/// A click on the Dock icon makes the Apps Menu the active app, though it has no window but
/// the panel. When the panel closes without opening anything, the Apps Menu must hand the focus
/// back to the app that was in front, or the keyboard goes nowhere. When a thing was opened,
/// that thing takes the focus itself. When another app was clicked, that app has it already.
public enum AppsMenuPanelClose: Equatable, Sendable {
    /// A thing was opened.
    case opened
    /// Escape, or a second click on the Dock icon.
    case dismissed
    /// A click elsewhere, or another window took the focus. When the click was on the Apps
    /// Menu's own Dock icon, the Dock makes the Apps Menu active a moment later.
    case clickOutside

    /// Whether the Apps Menu should give the focus back now: only while it is the active app
    /// with no panel open, and not after opening a thing.
    public func givesFocusBack(isActive: Bool, isPanelOpen: Bool) -> Bool {
        self != .opened && isActive && !isPanelOpen
    }
}
