import CoreGraphics
import Foundation

/// How a name fits under its icon in the grid: on one line, or two, at the same size, centered.
///
/// - A name that fits on one line is one line.
/// - Otherwise it breaks between words, at the last break where the first line still fits. A
///   first word too long for a line breaks inside the word.
/// - A rest too long for the second line is cut in the middle of that line with "…", the way
///   the Finder cuts an icon's name, so the end of the name stays: "Microsoft Remot…top Beta".
///
/// The measure is handed in, so the rule is tested without fonts; the views measure with the
/// font they draw in.
public enum AppsMenuGridName {
    public struct Lines: Equatable, Sendable {
        /// One or two lines, as drawn.
        public let lines: [String]
        /// Whether part of the name is left out, so the full name shows on hover.
        public let isCut: Bool

        public init(lines: [String], isCut: Bool) {
            self.lines = lines
            self.isCut = isCut
        }

        /// The lines joined for one `Text`.
        public var text: String { lines.joined(separator: "\n") }
    }

    public static let ellipsis = "…"

    /// The lines for `name` in `width` points, with `measure` giving a string's width.
    public static func lines(_ name: String, width: CGFloat, measure: (String) -> CGFloat) -> Lines {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || measure(name) <= width { return Lines(lines: [name], isCut: false) }
        let characters = Array(name)

        // The first line: up to the last break between words that fits, else as many letters
        // as fit, and at least one so the name always moves on.
        var firstEnd = 0
        for index in characters.indices where characters[index].isWhitespace && index > 0 {
            let candidate = String(characters[..<index]).trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty && measure(candidate) <= width { firstEnd = index }
        }
        if firstEnd == 0 {
            firstEnd = 1
            while firstEnd < characters.count && measure(String(characters[..<(firstEnd + 1)])) <= width {
                firstEnd += 1
            }
        }
        let first = String(characters[..<firstEnd]).trimmingCharacters(in: .whitespaces)
        let rest = String(characters[firstEnd...]).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return Lines(lines: [first], isCut: false) }
        if measure(rest) <= width { return Lines(lines: [first, rest], isCut: false) }
        return Lines(lines: [first, cutInTheMiddle(rest, width: width, measure: measure)], isCut: true)
    }

    /// `text` with letters taken out of its middle and "…" in their place, keeping as many as
    /// fit in `width`, one more at the end than at the start when they are odd.
    public static func cutInTheMiddle(_ text: String, width: CGFloat, measure: (String) -> CGFloat) -> String {
        let characters = Array(text)
        func kept(_ count: Int) -> String {
            let head = count / 2
            let tail = count - head
            let start = String(characters[..<head]).trimmingCharacters(in: .whitespaces)
            let end = String(characters[(characters.count - tail)...]).trimmingCharacters(in: .whitespaces)
            return start + ellipsis + end
        }
        var best = ellipsis
        for count in stride(from: 1, to: characters.count, by: 1) {
            let candidate = kept(count)
            if measure(candidate) <= width { best = candidate } else { break }
        }
        return best
    }
}
