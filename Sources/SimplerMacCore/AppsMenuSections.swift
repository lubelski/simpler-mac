import Foundation

/// Optional labeled sections in the Apps Menu.
///
/// - A thing sits in one section, or in none. A section is a name.
/// - A menu with no sections is one run of things under no heading, as before sections.
/// - Once the menu has a section, each section shows under its name, in the person's order, and
///   the things in no section show last, under "Unfiled". "Unfiled" is a fixed label, not a
///   stored section: it cannot be renamed, removed or moved, and it shows only while it holds
///   something. Within each group, things stay in the order they were added.
/// - "Unfiled", in any letter case, is never a section's name: typed as one it means no
///   section, and a section by that name in a file is read as no section.
/// - A section stays until it is removed, even while nothing is in it, so a section made in
///   Edit Sections can be filled afterwards. The panel leaves out a section with nothing in it;
///   Settings shows it, so things can be dragged into it.
/// - Names are compared ignoring case, so "New Section…" with a name that is there already
///   moves the thing into that section rather than making a second one.
public enum AppsMenuSections {
    /// The fixed label over the things in no section, once the menu has sections.
    public static let unfiledTitle = "Unfiled"

    /// What a group shows over its things.
    public enum Heading: Hashable, Sendable {
        /// No heading: the menu has no sections, or a search shows its matches.
        case none
        /// A section, by its name.
        case section(String)
        /// The things in no section, last.
        case unfiled
    }

    /// One run of things in the menu's display order, with its heading.
    public struct Group: Equatable, Sendable, Identifiable {
        public let heading: Heading
        public let things: [AppsMenuThing]

        public init(heading: Heading, things: [AppsMenuThing]) {
            self.heading = heading
            self.things = things
        }

        /// The words over the group, or nil for none.
        public var title: String? {
            switch heading {
            case .none: nil
            case .section(let name): name
            case .unfiled: AppsMenuSections.unfiledTitle
            }
        }

        public var id: String {
            switch heading {
            case .none: "no-heading"
            case .section(let name): "section:\(name)"
            case .unfiled: "unfiled"
            }
        }

        /// Where a thing dropped on this group goes, or nil for a group under no heading.
        public var dropTarget: AppsMenuDropTarget? {
            switch heading {
            case .none: nil
            case .section(let name): .section(name)
            case .unfiled: .unfiled
            }
        }
    }

    /// The groups to show: each section in order, then the things in no section under
    /// "Unfiled". With no section to show, the things are one run under no heading.
    ///
    /// - Parameter includingEmptySections: true for Settings, which shows a section with nothing
    ///   in it so things can be dragged there. The panel leaves such a section out.
    public static func groups(_ contents: AppsMenuContents, includingEmptySections: Bool = false) -> [Group] {
        let loose = contents.things.filter { $0.section == nil }
        var groups: [Group] = []
        for section in contents.sections {
            let things = contents.things.filter { $0.section == section }
            if !things.isEmpty || includingEmptySections { groups.append(Group(heading: .section(section), things: things)) }
        }
        guard !groups.isEmpty else {
            return loose.isEmpty ? [] : [Group(heading: .none, things: loose)]
        }
        if !loose.isEmpty { groups.append(Group(heading: .unfiled, things: loose)) }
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
        return matches.isEmpty ? [] : [Group(heading: .none, things: matches)]
    }

    /// Whether a typed name is "Unfiled", in any letter case, which is never a section's name.
    public static func isUnfiled(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).compare(unfiledTitle, options: [.caseInsensitive]) == .orderedSame
    }

    /// A section name as typed, trimmed, or nil for one that is blank or is "Unfiled".
    public static func cleaned(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
              !isUnfiled(trimmed)
        else { return nil }
        return trimmed
    }

    /// Why a typed name cannot be used, in plain words, or nil for one that can.
    public static func problem(withName name: String) -> String? {
        isUnfiled(name) ? "“\(unfiledTitle)” is kept for things in no section." : nil
    }

    /// The sections in the person's order, once each, without blank names or "Unfiled", and
    /// with any section a thing names but the list lacks added at the end. A section with
    /// nothing in it stays.
    public static func normalized(sections: [String], things: [AppsMenuThing]) -> [String] {
        var result: [String] = []
        for name in sections {
            guard let name = cleaned(name), !result.contains(name) else { continue }
            result.append(name)
        }
        for name in things.compactMap(\.section) where !result.contains(name) {
            result.append(name)
        }
        return result
    }

    /// The existing section a typed name means, ignoring case, or nil.
    public static func existing(_ name: String, in contents: AppsMenuContents) -> String? {
        existing(name, in: contents.sections)
    }

    static func existing(_ name: String, in sections: [String]) -> String? {
        sections.first { $0.compare(name, options: [.caseInsensitive]) == .orderedSame }
    }

    /// A name for a new section that no section has yet: "New Section", then "New Section 2"
    /// and on.
    public static func newSectionName(in contents: AppsMenuContents) -> String {
        let base = "New Section"
        if existing(base, in: contents) == nil { return base }
        var number = 2
        while existing("\(base) \(number)", in: contents) != nil { number += 1 }
        return "\(base) \(number)"
    }
}

/// Where a thing is dropped in Settings: on a section, or on "Unfiled".
public enum AppsMenuDropTarget: Hashable, Sendable {
    case section(String)
    case unfiled
}

/// What dropping a thing on a section does in Settings. Dragging moves a thing between
/// sections; it never reorders things, which keep the order they were added in.
public enum AppsMenuSectionDrop {
    public enum Outcome: Equatable, Sendable {
        /// Nothing changes: the menu has no sections, the thing or section is not there, or the
        /// thing is in that section already.
        case nothing
        /// The thing moves into the section, or out of every section for nil.
        case move(toSection: String?)
    }

    public static func outcome(of id: UUID, onto target: AppsMenuDropTarget, in contents: AppsMenuContents) -> Outcome {
        guard !contents.sections.isEmpty, let thing = contents.things.first(where: { $0.id == id }) else { return .nothing }
        let destination: String?
        switch target {
        case .unfiled:
            destination = nil
        case .section(let name):
            guard contents.sections.contains(name) else { return .nothing }
            destination = name
        }
        return thing.section == destination ? .nothing : .move(toSection: destination)
    }
}

extension AppsMenuContents {
    /// Adds things at the end, in the order given.
    public mutating func add(_ new: [AppsMenuThing]) {
        update { things, _ in things += new }
    }

    /// Puts a changed thing back in its place. Its section stays as it was, and so does what a
    /// click on it does while it is still the same app.
    public mutating func replace(_ thing: AppsMenuThing) {
        update { things, _ in
            guard let index = things.firstIndex(where: { $0.id == thing.id }) else { return }
            var changed = thing
            changed.section = things[index].section
            if case .app(let old) = things[index].kind, case .app(var new) = changed.kind, new.whenClicked == nil,
               old.path == new.path || (old.bundleIdentifier != nil && old.bundleIdentifier == new.bundleIdentifier) {
                new.whenClicked = old.whenClicked
                changed.kind = .app(new)
            }
            things[index] = changed
        }
    }

    public mutating func remove(_ id: UUID) {
        update { things, _ in things.removeAll { $0.id == id } }
    }

    /// Moves a thing into a section, or out of every section for nil. A name that matches an
    /// existing section, ignoring case, is that section; a new name makes a new section, last.
    /// A blank name, or "Unfiled", is no section. The section it leaves stays, even when empty.
    public mutating func move(_ id: UUID, toSection name: String?) {
        let target = AppsMenuSections.cleaned(name).map { AppsMenuSections.existing($0, in: self) ?? $0 }
        update { things, sections in
            guard let index = things.firstIndex(where: { $0.id == id }) else { return }
            things[index].section = target
            if let target, !sections.contains(target) { sections.append(target) }
        }
    }

    /// Renames a section, keeping its place. A name that matches another section, ignoring
    /// case, joins the two, in the place of the one that was there. A blank name, or
    /// "Unfiled", changes nothing.
    public mutating func renameSection(_ old: String, to new: String) {
        guard let cleaned = AppsMenuSections.cleaned(new), sections.contains(old) else { return }
        let other = sections.first { $0 != old && $0.compare(cleaned, options: [.caseInsensitive]) == .orderedSame }
        let target = other ?? cleaned
        update { things, sections in
            for index in things.indices where things[index].section == old {
                things[index].section = target
            }
            if other == nil, let place = sections.firstIndex(of: old) {
                sections[place] = target
            } else {
                sections.removeAll { $0 == old }
            }
        }
    }

    /// Removes a section and keeps its things, now in no section, under "Unfiled".
    public mutating func removeSection(_ name: String) {
        update { things, sections in
            for index in things.indices where things[index].section == name {
                things[index].section = nil
            }
            sections.removeAll { $0 == name }
        }
    }

    /// Makes a section, last, with nothing in it yet. A name that matches an existing section,
    /// ignoring case, makes nothing. Returns the section's name, or nil for a blank name or
    /// "Unfiled".
    @discardableResult
    public mutating func addSection(_ name: String) -> String? {
        guard let cleaned = AppsMenuSections.cleaned(name) else { return nil }
        if let existing = AppsMenuSections.existing(cleaned, in: self) { return existing }
        update { _, sections in sections.append(cleaned) }
        return cleaned
    }

    /// Puts the sections at `offsets` before the section at `destination`, as a list's drag to
    /// reorder reports it: `destination` counts the sections before the move.
    public mutating func moveSections(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let valid = offsets.filter { sections.indices.contains($0) }
        guard !valid.isEmpty else { return }
        update { _, sections in
            let moving = valid.map { sections[$0] }
            let before = valid.filter { $0 < destination }.count
            for index in valid.sorted(by: >) { sections.remove(at: index) }
            let target = min(max(destination - before, 0), sections.count)
            sections.insert(contentsOf: moving, at: target)
        }
    }

    /// Moves a section one place up (-1) or down (+1), as the keyboard does in Edit Sections.
    /// At the top or the bottom it stays.
    public mutating func moveSection(_ name: String, by step: Int) {
        guard let index = sections.firstIndex(of: name) else { return }
        let target = index + step
        guard sections.indices.contains(target) else { return }
        moveSections(fromOffsets: [index], toOffset: step > 0 ? target + 1 : target)
    }

    /// Moves a thing as dropping it on `target` in Settings does. See `AppsMenuSectionDrop`.
    /// True when it moved.
    @discardableResult
    public mutating func drop(_ id: UUID, onto target: AppsMenuDropTarget) -> Bool {
        guard case .move(let section) = AppsMenuSectionDrop.outcome(of: id, onto: target, in: self) else { return false }
        move(id, toSection: section)
        return true
    }

    /// Sets what a click on an app does. Only a choice the app offers
    /// (`AppsMenuNewWindowApps`) is kept; any other means open the app.
    public mutating func setWhenClicked(_ id: UUID, to choice: AppsMenuClickChoice) {
        update { things, _ in
            guard let index = things.firstIndex(where: { $0.id == id }), case .app(var app) = things[index].kind else { return }
            let offered = AppsMenuNewWindowApps.choices(for: app.bundleIdentifier)
            app.whenClicked = offered.contains(choice) && choice != .openApp ? choice : nil
            things[index].kind = .app(app)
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
