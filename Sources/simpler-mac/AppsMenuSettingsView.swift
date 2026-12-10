import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI
import UniformTypeIdentifiers

/// The Apps Menu's page in Settings, under the standard header and switch: how the panel shows
/// its things, the things themselves, and the one way to add more.
///
/// Things stay in the order they were added. A right-click on a thing opens, changes or removes
/// it, and the Delete key removes the selected one. The page's own grid or list choice is in
/// the "…" menu, and the page opens matching the panel's. The things sit in an area of fixed
/// height, so adding a thing or switching the view moves nothing else on the page.
struct AppsMenuSettingsSections: View {
    let library: AppsMenuLibrary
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
                Menu("Add App…") {
                    Button("Add Web Page…") { sheet = .webPage(nil) }
                    Button("Add Settings Page…") { sheet = .settingsPage(nil) }
                } primaryAction: {
                    addApps()
                }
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
            case .webPage(let thing):
                WebPageSheet(thing: thing) { result in
                    if let result { thing == nil ? library.add([result]) : library.replace(result) }
                    self.sheet = nil
                }
            case .settingsPage(let thing):
                SettingsPageSheet(thing: thing, inMenu: library.settingsPagesInMenu) { result in
                    if let result { thing == nil ? library.add([result]) : library.replace(result) }
                    self.sheet = nil
                }
            }
        }
    }

    /// The things, as a grid or a list, in an area of fixed height that scrolls when full.
    @ViewBuilder private var things: some View {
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
                    switch shownLayout {
                    case .grid:
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 4)], spacing: 6) {
                            ForEach(library.things) { thing in
                                tile(thing)
                            }
                        }
                        .padding(4)
                    case .list:
                        LazyVStack(spacing: 0) {
                            ForEach(library.things) { thing in
                                row(thing)
                                if thing.id != library.things.last?.id { Divider().padding(.leading, 38) }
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
        Button("Change…") { change(thing) }
        Divider()
        Button("Remove from Apps Menu") { remove(thing.id) }
    }

    private func select(_ thing: AppsMenuThing) {
        selection = thing.id
        thingsFocused = true
    }

    private func remove(_ id: UUID) {
        library.remove(id)
        if selection == id { selection = nil }
    }

    private func change(_ thing: AppsMenuThing) {
        select(thing)
        switch thing.kind {
        case .app: chooseApps(replacing: thing)
        case .webPage: sheet = .webPage(thing)
        case .settingsPage: sheet = .settingsPage(thing)
        }
    }

    private func addApps() {
        chooseApps(replacing: nil)
    }

    /// The standard open panel at /Applications. Several apps can be added at once; one that is
    /// in the menu already is not added again. To change an app, one is chosen in its place.
    private func chooseApps(replacing old: AppsMenuThing?) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = old == nil
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = old == nil ? "Add" : "Choose"
        panel.message = old == nil ? "Choose the apps to add to the Apps Menu." : "Choose the app to put in place of “\(old!.name)”."
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            let chosen = panel.urls.map { url -> AppsMenuThing in
                let bundle = Bundle(url: url)
                return AppsMenuThing(
                    id: old?.id ?? UUID(), name: AppsMenuOpener.displayName(of: url),
                    kind: .app(.init(path: url.path, bundleIdentifier: bundle?.bundleIdentifier)))
            }
            if old != nil, let first = chosen.first {
                library.replace(first)
            } else {
                library.add(chosen.filter { thing in
                    guard case .app(let app) = thing.kind else { return false }
                    return !library.containsApp(at: URL(filePath: app.path), bundleIdentifier: app.bundleIdentifier)
                })
            }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(panel.runModal())
        }
    }
}

/// Which sheet the page shows: adding or changing a web page or a settings page.
enum AppsMenuSheet: Identifiable {
    case webPage(AppsMenuThing?)
    case settingsPage(AppsMenuThing?)

    var id: String {
        switch self {
        case .webPage(let thing): "web-\(thing?.id.uuidString ?? "new")"
        case .settingsPage(let thing): "settings-\(thing?.id.uuidString ?? "new")"
        }
    }
}

/// Adds a web page, or changes one: a name, an address, and the browser it opens in.
struct WebPageSheet: View {
    let thing: AppsMenuThing?
    /// The new or changed page, or nil for Cancel.
    let done: (AppsMenuThing?) -> Void
    @State private var name: String
    @State private var address: String
    @State private var browserID: String
    private let browsers: [AppsMenuOpener.Browser]

    init(thing: AppsMenuThing?, done: @escaping (AppsMenuThing?) -> Void) {
        self.thing = thing
        self.done = done
        var browsers = AppsMenuOpener.browsers()
        var page: AppsMenuThing.WebPage?
        if let thing, case .webPage(let existing) = thing.kind {
            page = existing
            if !browsers.contains(where: { $0.bundleIdentifier == existing.browserBundleIdentifier }) {
                browsers.append(.init(bundleIdentifier: existing.browserBundleIdentifier, name: existing.browserName))
            }
        }
        self.browsers = browsers
        _name = State(initialValue: thing?.name ?? "")
        _address = State(initialValue: page?.address ?? "")
        _browserID = State(initialValue: page?.browserBundleIdentifier ?? browsers.first?.bundleIdentifier ?? "")
    }

    private var url: URL? { WebAddress.normalized(address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(thing == nil ? "Add a Web Page" : "Change “\(thing!.name)”")
                .font(.headline)
                .padding([.horizontal, .top], 20)
            Form {
                TextField("Name", text: $name, prompt: Text("Bank"))
                TextField("Address", text: $address, prompt: Text("example.com"))
                Picker("Opens in", selection: $browserID) {
                    ForEach(browsers) { Text($0.name).tag($0.bundleIdentifier) }
                }
                // Reserve the line, so the sheet does not grow when it shows.
                Text(!address.isEmpty && url == nil ? "Type a web address, such as example.com." : " ")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { done(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(thing == nil ? "Add" : "Save") { finish() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(url == nil || browsers.isEmpty)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
    }

    private func finish() {
        guard let url, let browser = browsers.first(where: { $0.bundleIdentifier == browserID }) ?? browsers.first else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        done(AppsMenuThing(
            id: thing?.id ?? UUID(), name: trimmed.isEmpty ? WebAddress.suggestedName(for: url) : trimmed,
            kind: .webPage(.init(address: url.absoluteString, browserBundleIdentifier: browser.bundleIdentifier,
                                 browserName: browser.name))))
    }
}

/// Adds a page of System Settings, or changes which page a thing opens, from a short fixed
/// list. A page already in the menu cannot be added twice.
struct SettingsPageSheet: View {
    let thing: AppsMenuThing?
    let inMenu: Set<SystemSettingsPage>
    let done: (AppsMenuThing?) -> Void
    @State private var chosen: SystemSettingsPage?

    init(thing: AppsMenuThing?, inMenu: Set<SystemSettingsPage>, done: @escaping (AppsMenuThing?) -> Void) {
        self.thing = thing
        self.inMenu = inMenu
        self.done = done
        if let thing, case .settingsPage(let page) = thing.kind {
            _chosen = State(initialValue: page)
        }
    }

    private func isTaken(_ page: SystemSettingsPage) -> Bool {
        guard inMenu.contains(page) else { return false }
        if let thing, case .settingsPage(let current) = thing.kind, current == page { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(thing == nil ? "Add a Page of System Settings" : "Change “\(thing!.name)”")
                .font(.headline)
            List(SystemSettingsPage.allCases, selection: $chosen) { page in
                HStack(spacing: 10) {
                    AppsMenuThingIcon(
                        thing: AppsMenuThing(name: page.name, kind: .settingsPage(page)), size: 22, storage: .inMemory)
                    Text(page.name)
                    Spacer()
                    if isTaken(page) {
                        Text("In the menu").foregroundStyle(.secondary)
                    }
                }
                .tag(page)
                .selectionDisabled(isTaken(page))
            }
            .listStyle(.bordered)
            .alternatingRowBackgrounds()
            .frame(height: 300)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { done(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(thing == nil ? "Add" : "Save") {
                    guard let chosen else { return }
                    done(AppsMenuThing(id: thing?.id ?? UUID(), name: chosen.menuName, kind: .settingsPage(chosen)))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen == nil || chosen.map(isTaken) ?? true)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
