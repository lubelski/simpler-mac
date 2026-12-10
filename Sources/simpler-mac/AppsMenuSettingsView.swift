import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI
import UniformTypeIdentifiers

/// The Apps Menu's page in Settings, under the standard header and switch: how the panel shows
/// its things, the things themselves under their sections' headings, and one Add button.
///
/// Things stay in the order they were added, and sections in the person's order, with the
/// things in no section last, under "Unfiled", once there are sections. A right-click on a
/// thing opens it, changes it, moves it to a section or removes it, and the Delete key removes
/// the selected one. A thing dragged onto another section, or onto "Unfiled", moves there; it
/// is not a way to reorder things. The page's "…" menu holds its own grid or list choice, and
/// "Edit Sections…", where sections are made, put in order, renamed and removed. The page opens
/// matching the panel's view. The things sit in an area that takes the window's free height
/// (`thingsHeight`) and scrolls when they do not fit, so adding a thing or switching the view
/// moves nothing else on the page. After an Add, the area scrolls to the first new thing.
struct AppsMenuSettingsSections: View {
    let library: AppsMenuLibrary
    /// Where the Add sheet finds what is on the Mac. Renders hand it placeholders.
    var sources: AppsMenuAddSources = .live
    /// The things area's height: the window's free height, at least `minimumThingsHeight`.
    var thingsHeight: CGFloat = Self.minimumThingsHeight
    /// The page's own view, which starts as the panel's.
    @State private var pageLayout: AppsMenuLayout?
    @State private var selection: UUID?
    @State private var sheet: AppsMenuSheet?
    /// The group a dragged thing is over, which shows the drop highlight.
    @State private var dropTargetGroup: String?
    @FocusState private var thingsFocused: Bool

    static let minimumThingsHeight: CGFloat = 236
    /// The name under a tile in the page's grid: the font, and the narrowest the label gets
    /// (the grid's narrowest column, 84 points, less the tile's padding).
    static let tileNameFont = NSFont.preferredFont(forTextStyle: .callout)
    static let tileNameWidth: CGFloat = 76

    private var shownLayout: AppsMenuLayout { pageLayout ?? library.contents.layout }

    var body: some View {
        Section {
            LabeledContent("In the Dock, show the menu as") {
                Picker("In the Dock, show the menu as", selection: Binding(
                    get: { library.contents.layout }, set: { library.setLayout($0) })
                ) {
                    ForEach(AppsMenuLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("In the menu").fontWeight(.semibold)
                Text(AppsMenuWords.count(library.things.count))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Menu {
                    Picker("Show as", selection: Binding(get: { shownLayout }, set: { pageLayout = $0 })) {
                        Text("Show as Grid").tag(AppsMenuLayout.grid)
                        Text("Show as List").tag(AppsMenuLayout.list)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Divider()
                    Button("Edit Sections…") { sheet = .editSections }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Show this page’s things as a grid or a list, or edit the sections")
                .accessibilityLabel("View")
            }
            things
            HStack(spacing: 12) {
                Button("Add…") { sheet = .add }
                    .fixedSize()
                // Kept in place with nothing to right-click, so the row does not change.
                Text(AppsMenuWords.settingsHelp)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .opacity(library.things.isEmpty ? 0 : 1)
                    .accessibilityHidden(library.things.isEmpty)
                Spacer(minLength: 0)
            }
            if let problem = library.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add:
                AppsMenuAddSheet(library: library, replacing: nil, sources: sources) { self.sheet = nil }
            case .change(let thing):
                AppsMenuAddSheet(library: library, replacing: thing, sources: sources) { self.sheet = nil }
            case .newSection(let id):
                SectionNameSheet(title: "New Section", action: "Move", initial: "") { name in
                    if let name { library.move(id, toSection: name) }
                    self.sheet = nil
                }
            case .editSections:
                AppsMenuEditSectionsSheet(library: library) { self.sheet = nil }
            }
        }
    }

    /// The things, as a grid or a list under their sections' headings, in an area of fixed
    /// height that scrolls when full. A section with nothing in it shows too, so things can be
    /// dragged into it.
    @ViewBuilder private var things: some View {
        let groups = AppsMenuSections.groups(library.contents, includingEmptySections: true)
        Group {
            if library.things.isEmpty {
                Text(AppsMenuWords.settingsEmpty)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(groups) { group in groupView(group) }
                        }
                    }
                    .onChange(of: library.things.map(\.id)) { old, new in
                        // After an Add, bring the first new thing into view.
                        let before = Set(old)
                        if let added = new.first(where: { !before.contains($0) }) {
                            withAnimation { proxy.scrollTo(added) }
                        }
                    }
                }
                .contentShape(Rectangle())
                // A click on empty space clears the selection.
                .onTapGesture { selection = nil }
            }
        }
        .frame(height: thingsHeight)
        .focusable()
        .focusEffectDisabled()
        .focused($thingsFocused)
        .onDeleteCommand {
            if let selection { remove(selection) }
        }
    }

    /// One section's heading and things, or "Unfiled"'s, which a dragged thing can be dropped
    /// on. Under no heading, with no sections, nothing can be dropped.
    @ViewBuilder private func groupView(_ group: AppsMenuSections.Group) -> some View {
        let content = VStack(alignment: .leading, spacing: 0) {
            if let title = group.title { heading(title) }
            if group.things.isEmpty {
                Text(AppsMenuWords.emptySection)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            }
            switch shownLayout {
            case .grid:
                if !group.things.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 4)], spacing: 6) {
                        ForEach(group.things) { thing in tile(thing).id(thing.id) }
                    }
                    .padding(4)
                }
            case .list:
                ForEach(group.things) { thing in
                    row(thing).id(thing.id)
                    if thing.id != group.things.last?.id { Divider().padding(.leading, 38) }
                }
            }
        }
        .padding(.bottom, 2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(dropTargetGroup == group.id ? 0.12 : 0)))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(dropTargetGroup == group.id ? 1 : 0))
        if let target = group.dropTarget {
            content
                .contentShape(Rectangle())
                .dropDestination(for: String.self) { items, _ in
                    dropTargetGroup = nil
                    let ids = items.compactMap(UUID.init(uuidString:))
                    var moved = false
                    for id in ids where library.drop(id, onto: target) { moved = true }
                    return moved
                } isTargeted: { over in
                    if over {
                        dropTargetGroup = group.id
                    } else if dropTargetGroup == group.id {
                        dropTargetGroup = nil
                    }
                }
        } else {
            content
        }
    }

    /// A section's heading, as the panel draws it. Sections are changed in Edit Sections.
    private func heading(_ title: String) -> some View {
        AppsMenuSectionHeading(title: title)
            .padding(.top, 10)
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    private func tile(_ thing: AppsMenuThing) -> some View {
        VStack(spacing: 5) {
            AppsMenuThingIcon(thing: thing, size: 48, storage: library.storage, pictureVersion: library.pictureVersion)
            AppsMenuGridNameLabel(name: thing.name, font: Self.tileNameFont, width: Self.tileNameWidth)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(selectionBackground(thing))
        .contentShape(Rectangle())
        .onTapGesture { select(thing) }
        .contextMenu { menu(for: thing) }
        .fullNameOnHover(thing.name, when: AppsMenuGridNameLabel.lines(
            thing.name, font: Self.tileNameFont, width: Self.tileNameWidth).isCut)
        .modifier(DraggableThing(thing: thing, library: library, isOn: !library.contents.sections.isEmpty))
    }

    private func row(_ thing: AppsMenuThing) -> some View {
        HStack(spacing: 10) {
            AppsMenuThingIcon(thing: thing, size: 22, storage: library.storage, pictureVersion: library.pictureVersion)
            Text(thing.name)
                .lineLimit(1)
            Spacer(minLength: 12)
            Text(thing.kindDescription)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
        .background(selectionBackground(thing))
        .contentShape(Rectangle())
        .onTapGesture { select(thing) }
        .contextMenu { menu(for: thing) }
        .modifier(DraggableThing(thing: thing, library: library, isOn: !library.contents.sections.isEmpty))
    }

    private func selectionBackground(_ thing: AppsMenuThing) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selection == thing.id
                  ? Color(nsColor: thingsFocused ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
                      .opacity(thingsFocused ? 0.3 : 1)
                  : .clear)
    }

    @ViewBuilder private func menu(for thing: AppsMenuThing) -> some View {
        Button("Open") { AppsMenuOpener.open(thing) }
        Button("Change…") {
            select(thing)
            sheet = .change(thing)
        }
        // Only for an app that can open a new window or tab, with only the choices it has.
        if case .app(let app) = thing.kind, AppsMenuNewWindowApps.offersChoices(app) {
            Menu("When Clicked") {
                ForEach(AppsMenuNewWindowApps.choices(for: app.bundleIdentifier)) { choice in
                    Toggle(choice.title, isOn: Binding(
                        get: { AppsMenuNewWindowApps.choice(for: app) == choice },
                        set: { if $0 { library.setWhenClicked(thing.id, to: choice) } }))
                }
            }
        }
        // In the order the page shows them, "Unfiled" last.
        Menu("Move to Section") {
            ForEach(library.contents.sections, id: \.self) { name in
                sectionChoice(name, for: thing, section: name)
            }
            if !library.contents.sections.isEmpty {
                sectionChoice(AppsMenuSections.unfiledTitle, for: thing, section: nil)
                Divider()
            }
            Button("New Section…") { sheet = .newSection(thing.id) }
        }
        Divider()
        Button("Remove from Apps Menu") { remove(thing.id) }
    }

    /// One choice in "Move to Section", ticked when the thing is there.
    private func sectionChoice(_ title: String, for thing: AppsMenuThing, section: String?) -> some View {
        Toggle(title, isOn: Binding(
            get: { thing.section == section },
            set: { if $0 { library.move(thing.id, toSection: section) } }))
    }

    private func select(_ thing: AppsMenuThing) {
        selection = thing.id
        thingsFocused = true
    }

    private func remove(_ id: UUID) {
        library.remove(id)
        if selection == id { selection = nil }
    }
}

/// Which sheet the page shows.
enum AppsMenuSheet: Identifiable {
    case add
    case change(AppsMenuThing)
    /// Asks for a section's name, then moves the thing there.
    case newSection(UUID)
    case editSections

    var id: String {
        switch self {
        case .add: "add"
        case .change(let thing): "change-\(thing.id.uuidString)"
        case .newSection(let id): "new-section-\(id.uuidString)"
        case .editSections: "edit-sections"
        }
    }
}

/// Lets a thing be dragged onto another section, while the menu has sections. What it carries
/// is the thing's ID as text; the preview is its icon.
private struct DraggableThing: ViewModifier {
    let thing: AppsMenuThing
    let library: AppsMenuLibrary
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.draggable(thing.id.uuidString) {
                AppsMenuThingIcon(thing: thing, size: 48, storage: library.storage, pictureVersion: library.pictureVersion)
            }
        } else {
            content
        }
    }
}

/// Asks for a section's name, for "New Section…" in a thing's "Move to Section" menu.
struct SectionNameSheet: View {
    let title: String
    let action: String
    /// The name, or nil for Cancel.
    let done: (String?) -> Void
    @State private var name: String

    init(title: String, action: String, initial: String, done: @escaping (String?) -> Void) {
        self.title = title
        self.action = action
        self.done = done
        _name = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField("Section name", text: $name, prompt: Text("Everyday"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(finish)
            // The line keeps its room when empty, so the sheet does not change size.
            Text(AppsMenuSections.problem(withName: name) ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { done(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(action, action: finish)
                    .keyboardShortcut(.defaultAction)
                    .disabled(AppsMenuSections.cleaned(name) == nil)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    private func finish() {
        guard let cleaned = AppsMenuSections.cleaned(name) else { return }
        done(cleaned)
    }
}
