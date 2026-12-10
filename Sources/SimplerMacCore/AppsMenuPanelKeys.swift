import Foundation

/// An arrow key, as the panel uses it to move its highlight.
public enum AppsMenuArrow: Equatable, Sendable, CaseIterable {
    case left, right, down, up

    /// The arrow for a virtual key code (`kVK_LeftArrow` and the others), or nil.
    public init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }
}

/// The panel's one highlight: the thing Return opens.
///
/// - Nothing is highlighted when the panel opens. The first arrow press highlights the first
///   thing, whichever arrow it is.
/// - Typing a search highlights the first match, and clearing the search clears the
///   highlight. The arrows then move on from there among the matches.
/// - Left and right move one thing back or forward in the menu's order, so in the grid they
///   run on from the end of one row to the start of the next, and from one section into the
///   next. In the list, up and down move one thing, and left and right do nothing.
/// - Up and down in the grid move to the row above or below, across a section's heading as if
///   it were not there, and keep the column. When that row is shorter and has no thing in the
///   column, they go to its last thing. Each section starts a new row, so rows can differ in
///   length in the middle of the menu, not only at its end.
/// - Section headings are never highlighted.
/// - While text is typed in the search field, left and right belong to the text, and up and
///   down step back and forward through the matches in order, in the grid as in the list, so
///   every match can be reached without leaving the field.
/// - At the first and last things the highlight stops. It does not wrap around.
/// - Moving the pointer over a thing highlights it too, so there is only ever one.
public enum AppsMenuHighlight {
    /// The index highlighted after an arrow press, among `count` things shown as one run, or nil
    /// when nothing is shown.
    public static func moved(
        from current: Int?, arrow: AppsMenuArrow, count: Int, layout: AppsMenuLayout,
        columns: Int = AppsMenuPanelSize.gridColumns
    ) -> Int? {
        moved(from: current, arrow: arrow, groupSizes: [count], layout: layout, columns: columns)
    }

    /// The index highlighted after an arrow press, among things shown in groups of
    /// `groupSizes` (the sections, in order, each starting a new row in the grid), counting
    /// across the groups as one run. Nil when nothing is shown.
    public static func moved(
        from current: Int?, arrow: AppsMenuArrow, groupSizes: [Int], layout: AppsMenuLayout,
        columns: Int = AppsMenuPanelSize.gridColumns
    ) -> Int? {
        let count = groupSizes.reduce(0, +)
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return 0 }
        let last = count - 1
        switch (layout, arrow) {
        case (.list, .up): return max(current - 1, 0)
        case (.list, .down): return min(current + 1, last)
        case (.list, .left), (.list, .right): return current
        case (.grid, .left): return max(current - 1, 0)
        case (.grid, .right): return min(current + 1, last)
        case (.grid, .up), (.grid, .down):
            let rows = gridRows(groupSizes: groupSizes, columns: columns)
            guard let row = rows.firstIndex(where: { $0.contains(current) }) else { return current }
            let column = current - rows[row].lowerBound
            let target = arrow == .up ? row - 1 : row + 1
            guard rows.indices.contains(target) else { return current }
            return rows[target].lowerBound + min(column, rows[target].count - 1)
        }
    }

    /// The grid's rows, as ranges of indices into the one run: each group fills rows of
    /// `columns`, and the next group starts a new row.
    public static func gridRows(groupSizes: [Int], columns: Int = AppsMenuPanelSize.gridColumns) -> [Range<Int>] {
        var rows: [Range<Int>] = []
        var start = 0
        for size in groupSizes where size > 0 {
            var offset = 0
            while offset < size {
                let length = min(columns, size - offset)
                rows.append((start + offset)..<(start + offset + length))
                offset += length
            }
            start += size
        }
        return rows
    }

    /// How the arrows move: as the panel is laid out, or one thing at a time in order, as in
    /// the list, while text is typed in the search field.
    public static func arrowLayout(panel: AppsMenuLayout, typingInSearch: Bool) -> AppsMenuLayout {
        typingInSearch ? .list : panel
    }

    /// The index highlighted after the search text changes to `query` with `matchCount`
    /// matches: the first match while there is text, else nothing.
    public static func afterSearch(query: String, matchCount: Int) -> Int? {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || matchCount == 0 ? nil : 0
    }
}

/// What a key does while the panel is open. The panel looks at each key as it arrives in the
/// app, before the search field and the system's text input see it, since those can keep a key
/// for themselves: an Escape that dismisses a suggestion left the panel open.
///
/// The search field does not have the keyboard focus when the panel opens. Typing a letter
/// moves the focus into it with that letter, and a click in it focuses it too.
public enum AppsMenuPanelKey {
    /// Virtual key codes (`kVK_Escape`, `kVK_Return`, `kVK_ANSI_KeypadEnter`).
    public static let escape: UInt16 = 53
    public static let returnKey: UInt16 = 36
    public static let enter: UInt16 = 76

    public enum Action: Equatable, Sendable {
        /// Close the panel.
        case close
        /// Open the highlighted thing, if there is one.
        case openHighlighted
        /// Move the highlight.
        case move(AppsMenuArrow)
        /// Move the focus into the search field, and let the key go on to it.
        case startSearch
        /// Leave the key to the window, such as to the search field while it has the focus.
        case pass
    }

    public static func action(
        keyCode: UInt16, characters: String?, hasCommandOrControl: Bool, isComposing: Bool,
        searchFieldFocused: Bool, searchTextIsEmpty: Bool
    ) -> Action {
        // An input method composing text gets every key, Escape included: it cancels the
        // composition. A shortcut is left to the window.
        if isComposing || hasCommandOrControl { return .pass }
        if keyCode == escape { return .close }
        if keyCode == returnKey || keyCode == enter { return .openHighlighted }
        if let arrow = AppsMenuArrow(keyCode: keyCode) {
            // Left and right move through the typed text while there is some to move through.
            if (arrow == .left || arrow == .right) && searchFieldFocused && !searchTextIsEmpty { return .pass }
            return .move(arrow)
        }
        if isTypedText(characters) { return searchFieldFocused ? .pass : .startSearch }
        return .pass
    }

    /// Whether a key's characters are text to type: not empty, no control character, not
    /// Delete, and none of the function keys' private-use characters.
    public static func isTypedText(_ characters: String?) -> Bool {
        guard let characters, !characters.isEmpty else { return false }
        return characters.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x20 && scalar.value != 0x7F && !(0xF700...0xF8FF).contains(scalar.value)
        }
    }
}
