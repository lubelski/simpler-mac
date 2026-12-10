import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI
import UniformTypeIdentifiers

/// The Apps Menu's page in Settings, under the standard header and switch: how the panel shows
/// its things, the things themselves under their sections' headings, and one Add button.
///
/// Things stay in the order they were added, and sections in the order they were made. A
/// right-click on a thing opens it, changes it, moves it to a section or removes it, and the
/// Delete key removes the selected one. A right-click on a heading renames or removes the
/// section. The page's own grid or list choice is in the "…" menu, and the page opens matching
/// the panel's. The things sit in an area of fixed height, so adding a thing or switching the
/// view moves nothing else on the page.
struct AppsMenuSettingsSections: View {
    let library: AppsMenuLibrary
    /// Where the Add sheet finds what is on the Mac. Renders hand it placeholders.
    var sources: AppsMenuAddSources = .live
    /// The page's own view, which starts as the panel's.
    @State private var pageLayout: AppsMenuLayout?
    @State private var selection: UUID?
    @State private var sheet: AppsMenuSheet?
    @FocusState private var thingsFocused: Bool

    static let thingsHeight: CGFloat = 236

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
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Show this page’s things as a grid or a list")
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
            case .renameSection(let old):
                SectionNameSheet(title: "Rename “\(old)”", action: "Rename", initial: old) { name in
                    if let name { library.renameSection(old, to: name) }
                    self.sheet = nil
                }
            }
        }
    }

    /// The things, as a grid or a list under their sections' headings, in an area of fixed
    /// height that scrolls when full.
    @ViewBuilder private var things: some View {
        let groups = AppsMenuSections.groups(library.contents)
        Group {
            if library.things.isEmpty {
                Text(AppsMenuWords.settingsEmpty)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            if let title = group.title { heading(title) }
                            switch shownLayout {
                            case .grid:
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 4)], spacing: 6) {
                                    ForEach(group.things) { thing in tile(thing) }
                                }
                                .padding(4)
                            case .list:
                                ForEach(group.things) { thing in
                                    row(thing)
                                    if thing.id != group.things.last?.id { Divider().padding(.leading, 38) }
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                // A click on empty space clears the selection.
                .onTapGesture { selection = nil }
            }
        }
        .frame(height: Self.thingsHeight)
        .focusable()
        .focusEffectDisabled()
        .focused($thingsFocused)
        .onDeleteCommand {
            if let selection { remove(selection) }
        }
    }

    /// A section's heading, as the panel draws it, with its own right-click menu.
    private func heading(_ title: String) -> some View {
        AppsMenuSectionHeading(title: title)
            .padding(.top, 10)
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Rename…") { sheet = .renameSection(title) }
                Button("Remove Section") { library.removeSection(title) }
            }
    }

    private func tile(_ thing: AppsMenuThing) -> some View {
        VStack(spacing: 5) {
            AppsMenuThingIcon(thing: thing, size: 48, storage: library.storage, pictureVersion: library.pictureVersion)
            Text(thing.name)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(selectionBackground(thing))
        .contentShape(Rectangle())
        .onTapGesture { select(thing) }
        .contextMenu { menu(for: thing) }
        .help(thing.name)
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
        Menu("Move to Section") {
            sectionChoice("No Section", for: thing, section: nil)
            ForEach(library.contents.sections, id: \.self) { name in
                sectionChoice(name, for: thing, section: name)
            }
            Divider()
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
    case renameSection(String)

    var id: String {
        switch self {
        case .add: "add"
        case .change(let thing): "change-\(thing.id.uuidString)"
        case .newSection(let id): "new-section-\(id.uuidString)"
        case .renameSection(let name): "rename-\(name)"
        }
    }
}

/// Asks for a section's name: for "New Section…", and for renaming one.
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
