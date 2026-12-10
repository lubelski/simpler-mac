import Foundation

/// Optional labeled sections in the Apps Menu.
///
/// - A thing sits in one section, or in none. A section is a name.
/// - Things with no section come first, under no heading. Then each section, under its name,
///   in the order the sections were made. Within each, things stay in the order they were
///   added. A menu with no sections is one run of things, as before sections.
/// - A section exists while a thing is in it. A section left empty goes away.
/// - Names are compared ignoring case, so "New Section…" with a name that is there already
///   moves the thing into that section rather than making a second one.
public enum AppsMenuSections {
    /// One run of things in the menu's display order, with its heading, or nil for the things
    /// with no section.
    public struct Group: Equatable, Sendable, Identifiable {
        public let title: String?
        public let things: [AppsMenuThing]
        public var id: String { title.map { "section:\($0)" } ?? "no-section" }

        public init(title: String?, things: [AppsMenuThing]) {
            self.title = title
            self.things = things
        }
    }

    /// The groups to show: things with no section first, then each section in order.
    public static func groups(_ contents: AppsMenuContents) -> [Group] {
        var groups: [Group] = []
        let loose = contents.things.filter { $0.section == nil }
        if !loose.isEmpty { groups.append(Group(title: nil, things: loose)) }
        for section in contents.sections {
            let things = contents.things.filter { $0.section == section }
            if !things.isEmpty { groups.append(Group(title: section, things: things)) }
        }
        return groups
    }

    /// Every thing in the order the panel shows them.
    public static func displayOrder(_ contents: AppsMenuContents) -> [AppsMenuThing] {
        groups(contents).flatMap(\.things)
    }

    /// What the panel shows for a search: with no text, the groups with their headings; with
    /// text, the matches in display order as one run with no headings, so the first match is
    /// the first thing shown and Return opens it.
    public static func shown(_ contents: AppsMenuContents, query: String) -> [Group] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return groups(contents) }
        let matches = AppsMenuFilter.matches(displayOrder(contents), query: query)
        return matches.isEmpty ? [] : [Group(title: nil, things: matches)]
    }

    /// A section name as typed, trimmed, or nil for one that is blank.
    public static func cleaned(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// The sections, in the order they were made, without any no thing is in, without repeats,
    /// and with any section a thing names but the list lacks added at the end.
    public static func normalized(sections: [String], things: [AppsMenuThing]) -> [String] {
        let used = Set(things.compactMap(\.section))
        var result: [String] = []
        for name in sections where used.contains(name) && !result.contains(name) {
            result.append(name)
        }
        for name in things.compactMap(\.section) where !result.contains(name) {
            result.append(name)
        }
        return result
    }

    /// The existing section a typed name means, ignoring case, or nil.
    public static func existing(_ name: String, in contents: AppsMenuContents) -> String? {
        contents.sections.first { $0.compare(name, options: [.caseInsensitive]) == .orderedSame }
    }
}

extension AppsMenuContents {
    /// Adds things at the end, in the order given.
    public mutating func add(_ new: [AppsMenuThing]) {
        update { things, _ in things += new }
    }

    /// Puts a changed thing back in its place. Its section stays as it was.
    public mutating func replace(_ thing: AppsMenuThing) {
        update { things, _ in
            guard let index = things.firstIndex(where: { $0.id == thing.id }) else { return }
            var changed = thing
            changed.section = things[index].section
            things[index] = changed
        }
    }

    public mutating func remove(_ id: UUID) {
        update { things, _ in things.removeAll { $0.id == id } }
    }

    /// Moves a thing into a section, or out of every section for nil. A name that matches an
    /// existing section, ignoring case, is that section; a new name makes a new section, last.
    /// A blank name is no section.
    public mutating func move(_ id: UUID, toSection name: String?) {
        let target = AppsMenuSections.cleaned(name).map { AppsMenuSections.existing($0, in: self) ?? $0 }
        update { things, sections in
            guard let index = things.firstIndex(where: { $0.id == id }) else { return }
            things[index].section = target
            if let target, !sections.contains(target) { sections.append(target) }
        }
    }

    /// Renames a section, keeping its place. A name that matches another section, ignoring
    /// case, joins the two, in the place of the one that was there. A blank name changes
    /// nothing.
    public mutating func renameSection(_ old: String, to new: String) {
        guard let cleaned = AppsMenuSections.cleaned(new), sections.contains(old) else { return }
        let other = sections.first { $0 != old && $0.compare(cleaned, options: [.caseInsensitive]) == .orderedSame }
        let target = other ?? cleaned
        update { things, sections in
            for index in things.indices where things[index].section == old {
                things[index].section = target
            }
            if other == nil, let place = sections.firstIndex(of: old) { sections[place] = target }
        }
    }

    /// Removes a section and keeps its things, now in no section.
    public mutating func removeSection(_ name: String) {
        update { things, _ in
            for index in things.indices where things[index].section == name {
                things[index].section = nil
            }
        }
    }

    /// Whether the app at `path`, or with `bundleIdentifier`, is in the menu.
    public func containsApp(path: String, bundleIdentifier: String?) -> Bool {
        func standard(_ path: String) -> String {
            let trimmed = (path as NSString).standardizingPath
            return trimmed.hasSuffix("/") && trimmed.count > 1 ? String(trimmed.dropLast()) : trimmed
        }
        let wanted = standard(path)
        return things.contains { thing in
            guard case .app(let app) = thing.kind else { return false }
            if standard(app.path) == wanted { return true }
            return bundleIdentifier != nil && app.bundleIdentifier == bundleIdentifier
        }
    }

    /// Whether the page of System Settings is in the menu.
    public func containsSettingsPage(_ extensionID: String) -> Bool {
        things.contains { thing in
            if case .settingsPage(let page) = thing.kind { page.extensionID == extensionID } else { false }
        }
    }
}
