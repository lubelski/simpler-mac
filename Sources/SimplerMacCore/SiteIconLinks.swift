import Foundation

/// Where a web page's picture might be, best first. Settings fetches the picture once, when a
/// web page is added or its address changes, and keeps it on disk. The panel never fetches.
///
/// A page names its pictures in `<link>` tags in its head: `apple-touch-icon`, the larger
/// picture made for a phone's home screen, and `icon`, the small one a browser shows in a
/// tab. The bigger the better, since the picture fills most of a tile. After those come the
/// two places sites keep them by convention.
public enum SiteIconLinks {
    /// The candidates for the page at `pageURL`, given its HTML. Without HTML, the two
    /// conventional places.
    public static func candidates(html: String?, pageURL: URL) -> [URL] {
        var found: [(url: URL, rank: Int, size: Int)] = []
        if let html {
            for tag in linkTags(in: html) {
                let attributes = attributes(of: tag)
                guard let rel = attributes["rel"]?.lowercased(), let href = attributes["href"], !href.isEmpty,
                      let url = URL(string: href, relativeTo: pageURL)?.absoluteURL,
                      url.scheme == "https" || url.scheme == "http"
                else { continue }
                let words = Set(rel.split(separator: " ").map(String.init))
                let size = largestSize(attributes["sizes"])
                if words.contains("apple-touch-icon") || words.contains("apple-touch-icon-precomposed") {
                    found.append((url, 0, size))
                } else if words.contains("icon") {
                    found.append((url, 1, size))
                }
            }
        }
        // Apple's first, then the larger of each kind first. A stable sort keeps the page's
        // order between equals.
        var ordered = found.enumerated().sorted { a, b in
            if a.element.rank != b.element.rank { return a.element.rank < b.element.rank }
            if a.element.size != b.element.size { return a.element.size > b.element.size }
            return a.offset < b.offset
        }.map(\.element.url)
        for conventional in ["/apple-touch-icon.png", "/favicon.ico"] {
            if let url = URL(string: conventional, relativeTo: pageURL)?.absoluteURL {
                ordered.append(url)
            }
        }
        var seen = Set<URL>()
        return ordered.filter { seen.insert($0).inserted }
    }

    /// Each `<link ...>` tag's text, without the angle brackets.
    static func linkTags(in html: String) -> [String] {
        var tags: [String] = []
        var rest = html[...]
        while let start = rest.range(of: "<link", options: .caseInsensitive) {
            let after = rest[start.upperBound...]
            // The tag name must end here, so "<linkfoo" is not a link.
            guard let next = after.first, next.isWhitespace || next == "/" || next == ">" else {
                rest = after
                continue
            }
            guard let end = after.firstIndex(of: ">") else { break }
            tags.append(String(after[..<end]))
            rest = after[after.index(after: end)...]
        }
        return tags
    }

    /// A tag's attributes, names in lower case. Values in double quotes, single quotes, or
    /// none.
    static func attributes(of tag: String) -> [String: String] {
        var result: [String: String] = [:]
        let characters = Array(tag)
        var index = 0
        func skipSpace() { while index < characters.count, characters[index].isWhitespace || characters[index] == "/" { index += 1 } }
        while index < characters.count {
            skipSpace()
            var name = ""
            while index < characters.count, !characters[index].isWhitespace, characters[index] != "=", characters[index] != "/" {
                name.append(characters[index])
                index += 1
            }
            while index < characters.count, characters[index].isWhitespace { index += 1 }
            var value = ""
            if index < characters.count, characters[index] == "=" {
                index += 1
                while index < characters.count, characters[index].isWhitespace { index += 1 }
                if index < characters.count, characters[index] == "\"" || characters[index] == "'" {
                    let quote = characters[index]
                    index += 1
                    while index < characters.count, characters[index] != quote {
                        value.append(characters[index])
                        index += 1
                    }
                    index += 1
                } else {
                    while index < characters.count, !characters[index].isWhitespace {
                        value.append(characters[index])
                        index += 1
                    }
                }
            }
            if !name.isEmpty, result[name.lowercased()] == nil {
                result[name.lowercased()] = decodeEntities(value)
            }
        }
        return result
    }

    /// The larger side of the largest size in a `sizes` attribute such as "32x32 180x180", or
    /// 0. "any", for a drawing that scales, counts as the largest.
    static func largestSize(_ sizes: String?) -> Int {
        guard let sizes else { return 0 }
        return sizes.lowercased().split(separator: " ").map { entry -> Int in
            if entry == "any" { return Int.max }
            return entry.split(separator: "x").compactMap { Int($0) }.max() ?? 0
        }.max() ?? 0
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
    }
}
