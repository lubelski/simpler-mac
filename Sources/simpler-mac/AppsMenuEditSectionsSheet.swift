import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI

/// "Edit Sections…", from the Apps Menu page's "…" menu: the sections in order, in the
/// platform's list.
///
/// - Drag a row to put the sections in order, or press Option-Command-Up or -Down on the
///   selected one.
/// - Double-click a row, or press Return, to rename it. A right-click on a row renames or
///   removes it too.
/// - "+" makes a new section, last, and starts renaming it. "−" or the Delete key removes the
///   selected one. Removing a section moves its things to Unfiled; it never removes a thing.
/// - "Unfiled" sits at the bottom, greyed, while there are sections and it holds something, so
///   the list shows the true order. It cannot be dragged, renamed or removed.
/// - Every change applies as it is made, and the one button is Done.
struct AppsMenuEditSectionsSheet: View {
    let library: AppsMenuLibrary
    let done: () -> Void
    /// The section being renamed, and the name as typed so far.
    @State private var editing: String?
    @State private var draft = ""
    @State private var selection: String?
    /// Why the last name typed was not used, or nil.
    @State private var problem: String?
    @FocusState private var fieldFocused: Bool

    init(library: AppsMenuLibrary, selection: String? = nil, done: @escaping () -> Void) {
        self.library = library
        self.done = done
        _selection = State(initialValue: selection)
    }

    private var sections: [String] { library.contents.sections }
    private var unfiledCount: Int { library.things.filter { $0.section == nil }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sections").font(.headline)
            VStack(spacing: 0) {
                list
                Divider()
                HStack(spacing: 0) {
                    Button(action: addSection) {
                        Image(systemName: "plus").frame(width: 24, height: 20)
                    }
                    .help("Add a section")
                    .accessibilityLabel("Add a section")
                    Divider().frame(height: 16)
                    Button { if let selection { remove(selection) } } label: {
                        Image(systemName: "minus").frame(width: 24, height: 20)
                    }
                    .disabled(selection == nil)
                    .help("Remove the selected section")
                    .accessibilityLabel("Remove the selected section")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(2)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
            // One line, always the same height: why a name was not used, or what removing does.
            Text(problem ?? AppsMenuWords.removingASection)
                .font(.callout)
                .foregroundStyle(problem == nil ? .secondary : Color(nsColor: .systemRed))
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") {
                    commitRename()
                    done()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background {
            // Option-Command-Up and -Down move the selected section, as in the row's menu.
            Group {
                Button("Move Up") { moveSelected(by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Move Down") { moveSelected(by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(sections, id: \.self) { name in
                row(name)
                    .tag(name)
                    .contextMenu {
                        Button("Rename") { startRename(name) }
                        Button("Move Up") { library.moveSection(name, by: -1) }
                            .disabled(sections.first == name)
                        Button("Move Down") { library.moveSection(name, by: 1) }
                            .disabled(sections.last == name)
                        Divider()
                        Button("Remove Section") { remove(name) }
                    }
            }
            .onMove { offsets, destination in
                commitRename()
                library.moveSections(fromOffsets: offsets, toOffset: destination)
            }
            // Unfiled shows as it does on the page: only once there are sections.
            if !sections.isEmpty && unfiledCount > 0 {
                HStack {
                    Text(AppsMenuSections.unfiledTitle)
                    Spacer()
                    Text("Always last")
                }
                .foregroundStyle(.tertiary)
                .selectionDisabled()
                .moveDisabled(true)
            }
        }
        .listStyle(.plain)
        .alternatingRowBackgrounds(.disabled)
        .frame(height: 200)
        .onDeleteCommand { if let selection, editing == nil { remove(selection) } }
        .onKeyPress(.return) {
            guard editing == nil, let selection else { return .ignored }
            startRename(selection)
            return .handled
        }
        .overlay {
            if sections.isEmpty {
                Text("No sections yet. Click + to add one.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func row(_ name: String) -> some View {
        HStack {
            if editing == name {
                TextField("Section name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: cancelRename)
                    .onChange(of: fieldFocused) { _, focused in if !focused { commitRename() } }
            } else {
                Text(name)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(AppsMenuWords.count(library.things.filter { $0.section == name }.count))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { startRename(name) })
        .accessibilityAction(named: "Rename") { startRename(name) }
    }

    private func addSection() {
        commitRename()
        guard let name = library.addSection(AppsMenuSections.newSectionName(in: library.contents)) else { return }
        selection = name
        startRename(name)
    }

    private func startRename(_ name: String) {
        if editing != nil && editing != name { commitRename() }
        problem = nil
        draft = name
        editing = name
        selection = name
        DispatchQueue.main.async { fieldFocused = true }
    }

    /// Uses the typed name, unless it is blank, "Unfiled", or another section's name, which
    /// leave the section as it was and say why.
    private func commitRename() {
        guard let old = editing else { return }
        editing = nil
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != old else { return }
        if let reason = AppsMenuSections.problem(withName: typed) {
            problem = reason
            return
        }
        guard let name = AppsMenuSections.cleaned(typed) else { return }
        if let other = AppsMenuSections.existing(name, in: library.contents), other != old {
            problem = "There is a section called “\(other)” already."
            return
        }
        library.renameSection(old, to: name)
        selection = name
    }

    private func cancelRename() {
        editing = nil
        problem = nil
    }

    private func remove(_ name: String) {
        if editing == name { editing = nil }
        let index = sections.firstIndex(of: name)
        library.removeSection(name)
        problem = nil
        // The selection moves to the section that took its place, or the one above.
        if let index, !sections.isEmpty {
            selection = sections[min(index, sections.count - 1)]
        } else {
            selection = nil
        }
    }

    private func moveSelected(by step: Int) {
        guard let selection, editing == nil else { return }
        library.moveSection(selection, by: step)
    }
}
