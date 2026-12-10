import AppKit
import AppsMenuKit
import SimplerMacCore
import SwiftUI
import UniformTypeIdentifiers

/// Where the Add sheet finds what is on the Mac: its apps, its pages of System Settings, the
/// browsers a web page can open in, and a web page's title. Renders hand it placeholders.
struct AppsMenuAddSources {
    var apps: @Sendable () async -> [IndexedApp]
    var settingsPages: @Sendable () async -> [IndexedSettingsPage]
    var browsers: @MainActor () -> [AppsMenuOpener.Browser]
    var title: @Sendable (URL) async -> String?

    static let live = AppsMenuAddSources(
        apps: { await AppsMenuIndexing.apps() },
        settingsPages: { await AppsMenuIndexing.settingsPages() },
        browsers: { AppsMenuOpener.browsers() },
        title: { await AppsMenuIndexing.title(of: $0) })
}

/// One sheet to add to the Apps Menu, "Add to the Apps Menu", in three parts:
///
/// - **Apps:** every app in the Mac's application folders, searchable, sorted by name. A click
///   ticks a row; several can be ticked. Apps already in the menu are grey and say so. "Choose
///   Another App…" opens the standard open panel for an app that lives somewhere else.
/// - **Settings:** every page of System Settings the Mac has, the same way.
/// - **Web Page:** an address, a name, and the browser it opens in. The name fills in from the
///   address until the person types one.
///
/// The lists are found when the sheet opens, not kept up to date in the background. With a
/// thing to change, the sheet opens on that thing's part, a click picks one row in place of the
/// thing, and the button reads "Change".
struct AppsMenuAddSheet: View {
    enum Part: String, CaseIterable, Identifiable {
        case apps, settings, webPage
        var id: String { rawValue }
        var title: String {
            switch self {
            case .apps: "Apps"
            case .settings: "Settings"
            case .webPage: "Web Page"
            }
        }
    }

    let library: AppsMenuLibrary
    /// The thing to change, or nil to add.
    let replacing: AppsMenuThing?
    let sources: AppsMenuAddSources
    let dismiss: () -> Void

    @State private var part: Part
    @State private var query: String
    @State private var apps: [IndexedApp]?
    @State private var settingsPages: [IndexedSettingsPage]?
    /// The ticked rows: app paths and settings extension IDs.
    @State private var ticked: Set<String>
    @State private var address: String
    @State private var name: String
    @State private var browserID: String
    /// The name the sheet put in itself, so it knows which names the person typed.
    @State private var lastFilledName: String?
    @State private var titleTask: Task<Void, Never>?
    private let browsers: [AppsMenuOpener.Browser]

    init(
        library: AppsMenuLibrary, replacing: AppsMenuThing?, sources: AppsMenuAddSources,
        part: Part? = nil, query: String = "", ticked: Set<String> = [], apps: [IndexedApp]? = nil,
        settingsPages: [IndexedSettingsPage]? = nil, address: String? = nil, name: String? = nil,
        dismiss: @escaping () -> Void
    ) {
        self.library = library
        self.replacing = replacing
        self.sources = sources
        self.dismiss = dismiss
        var browsers = sources.browsers()
        var page: AppsMenuThing.WebPage?
        var initialPart = part ?? .apps
        if let replacing {
            switch replacing.kind {
            case .app: initialPart = .apps
            case .settingsPage: initialPart = .settings
            case .webPage(let existing):
                initialPart = .webPage
                page = existing
                if !browsers.contains(where: { $0.bundleIdentifier == existing.browserBundleIdentifier }) {
                    browsers.append(.init(bundleIdentifier: existing.browserBundleIdentifier, name: existing.browserName))
                }
            }
        }
        self.browsers = browsers
        _part = State(initialValue: initialPart)
        _query = State(initialValue: query)
        _apps = State(initialValue: apps)
        _settingsPages = State(initialValue: settingsPages)
        _ticked = State(initialValue: ticked)
        _address = State(initialValue: address ?? page?.address ?? "")
        _name = State(initialValue: name ?? replacing.flatMap { page == nil ? nil : $0.name } ?? "")
        _browserID = State(initialValue: page?.browserBundleIdentifier ?? browsers.first?.bundleIdentifier ?? "")
    }

    private var isChanging: Bool { replacing != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isChanging ? "Change “\(replacing!.name)”" : "Add to the Apps Menu")
                .font(.headline)
            HStack(spacing: 12) {
                if !isChanging {
                    Picker("Kind", selection: $part) {
                        ForEach(Part.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                // Searches the list in front of it only. The Web Page part keeps the field's
                // room, so the sheet does not shift when the part changes.
                TextField("Search", text: $query, prompt: Text("Search"))
                    .textFieldStyle(.roundedBorder)
                    .opacity(part == .webPage ? 0 : 1)
                    .disabled(part == .webPage)
                    .accessibilityHidden(part == .webPage)
            }
            Group {
                switch part {
                case .apps: appsList
                case .settings: settingsList
                case .webPage: webPageForm
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if part == .apps {
                    Button("Choose Another App…", action: chooseAnotherApp)
                        .buttonStyle(.link)
                }
                Spacer()
                Button("Cancel", role: .cancel, action: dismiss)
                    .keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: confirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
        }
        .padding(20)
        .frame(width: 520, height: 540)
        .task(id: part) { await load() }
        .onChange(of: part) { _, _ in query = "" }
        .onChange(of: address) { _, _ in fillName() }
    }

    // MARK: The lists

    @ViewBuilder private var appsList: some View {
        if let apps {
            pickList(
                AppsMenuSheetSearch.matches(apps, query: query, name: \.name), id: \.path,
                isInMenu: { app in
                    library.contents.containsApp(path: app.path, bundleIdentifier: app.bundleIdentifier)
                        && !isReplaced(app: app)
                },
                icon: { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().interpolation(.high)
                },
                name: \.name)
        } else {
            loading
        }
    }

    @ViewBuilder private var settingsList: some View {
        if let settingsPages {
            pickList(
                AppsMenuSheetSearch.matches(settingsPages, query: query, name: \.name), id: \.extensionID,
                isInMenu: { page in
                    library.contents.containsSettingsPage(page.extensionID) && !isReplaced(page: page)
                },
                icon: { page in
                    AppsMenuThingIcon(thing: AppsMenuThing(name: page.name, kind: .settingsPage(page.page)), size: 22, storage: .inMemory)
                },
                name: \.name)
        } else {
            loading
        }
    }

    private var loading: some View {
        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A searchable list of rows to tick. A row in the menu already is grey and says so.
    private func pickList<Item: Identifiable, IconView: View>(
        _ items: [Item], id: KeyPath<Item, String>, isInMenu: @escaping (Item) -> Bool,
        @ViewBuilder icon: @escaping (Item) -> IconView, name: KeyPath<Item, String>
    ) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    let key = item[keyPath: id]
                    let inMenu = isInMenu(item)
                    let isTicked = ticked.contains(key)
                    HStack(spacing: 10) {
                        icon(item).frame(width: 22, height: 22)
                        Text(item[keyPath: name])
                            .lineLimit(1)
                            .foregroundStyle(inMenu ? .secondary : .primary)
                        Spacer(minLength: 12)
                        if inMenu {
                            Text("In the menu").foregroundStyle(.secondary)
                        } else if isTicked {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isTicked ? Color.accentColor.opacity(0.14) : .clear))
                    .opacity(inMenu ? 0.6 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { if !inMenu { tick(key) } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isTicked ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(4)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
    }

    private func tick(_ key: String) {
        if isChanging {
            // Changing a thing picks one row in its place.
            ticked = ticked.contains(key) ? [] : [key]
        } else if ticked.contains(key) {
            ticked.remove(key)
        } else {
            ticked.insert(key)
        }
    }

    /// The thing being changed is in the menu, but may be picked again.
    private func isReplaced(app: IndexedApp) -> Bool {
        guard let replacing, case .app(let current) = replacing.kind else { return false }
        return AppsMenuContents(things: [replacing]).containsApp(path: app.path, bundleIdentifier: app.bundleIdentifier)
            && (current.bundleIdentifier == app.bundleIdentifier || current.path == app.path)
    }

    private func isReplaced(page: IndexedSettingsPage) -> Bool {
        guard let replacing, case .settingsPage(let current) = replacing.kind else { return false }
        return current.extensionID == page.extensionID
    }

    private func load() async {
        switch part {
        case .apps where apps == nil: apps = await sources.apps()
        case .settings where settingsPages == nil: settingsPages = await sources.settingsPages()
        default: break
        }
    }

    // MARK: The web page

    private var url: URL? { WebAddress.normalized(address) }

    private var webPageForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Address", text: $address, prompt: Text("example.com"))
                TextField("Name", text: $name, prompt: Text("Bank"))
                Picker("Opens in", selection: $browserID) {
                    ForEach(browsers) { Text($0.name).tag($0.bundleIdentifier) }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, -20)
            // Its line is kept while empty, so nothing moves when it shows.
            Text(!address.isEmpty && url == nil ? "Type a web address, such as example.com." : " ")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    /// Puts a name in from the address while the person has not typed one: the host at once,
    /// then the page's title if it comes back in time. See `WebPageNaming`.
    private func fillName() {
        titleTask?.cancel()
        guard let url, WebPageNaming.mayFill(currentName: name, lastFilled: lastFilledName) else { return }
        let host = WebPageNaming.suggestedName(title: nil, url: url)
        name = host
        lastFilledName = host
        let fetchTitle = sources.title
        titleTask = Task {
            // Wait for the typing to settle before going to the network.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let title = await fetchTitle(url)
            guard !Task.isCancelled, let title, WebAddress.normalized(address) == url,
                  WebPageNaming.mayFill(currentName: name, lastFilled: lastFilledName)
            else { return }
            let suggested = WebPageNaming.suggestedName(title: title, url: url)
            name = suggested
            lastFilledName = suggested
        }
    }

    // MARK: Adding

    private var confirmTitle: String {
        if isChanging { return "Change" }
        switch part {
        case .webPage: return "Add"
        case .apps, .settings: return ticked.isEmpty ? "Add" : "Add \(ticked.count)"
        }
    }

    private var canConfirm: Bool {
        switch part {
        case .webPage: url != nil && !browsers.isEmpty
        case .apps, .settings: !ticked.isEmpty
        }
    }

    private func confirm() {
        var new: [AppsMenuThing] = []
        switch part {
        case .apps:
            for app in (apps ?? []) where ticked.contains(app.path) {
                new.append(AppsMenuThing(
                    id: replacing?.id ?? UUID(), name: app.name,
                    kind: .app(.init(path: app.path, bundleIdentifier: app.bundleIdentifier))))
            }
        case .settings:
            for page in (settingsPages ?? []) where ticked.contains(page.extensionID) {
                new.append(AppsMenuThing(id: replacing?.id ?? UUID(), name: page.menuName, kind: .settingsPage(page.page)))
            }
        case .webPage:
            guard let url, let browser = browsers.first(where: { $0.bundleIdentifier == browserID }) ?? browsers.first else { return }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            new.append(AppsMenuThing(
                id: replacing?.id ?? UUID(), name: trimmed.isEmpty ? WebAddress.suggestedName(for: url) : trimmed,
                kind: .webPage(.init(address: url.absoluteString, browserBundleIdentifier: browser.bundleIdentifier,
                                     browserName: browser.name))))
        }
        if isChanging, let first = new.first {
            library.replace(first)
        } else {
            library.add(new)
        }
        titleTask?.cancel()
        dismiss()
    }

    /// The standard open panel, for an app outside the application folders. Several can be
    /// chosen; one already in the menu is not added twice. It closes this sheet when it adds.
    private func chooseAnotherApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = !isChanging
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = isChanging ? "Choose" : "Add"
        panel.message = isChanging
            ? "Choose the app to put in place of “\(replacing!.name)”."
            : "Choose the apps to add to the Apps Menu."
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            let chosen = panel.urls.map { url in
                AppsMenuThing(
                    id: replacing?.id ?? UUID(), name: AppsMenuOpener.displayName(of: url),
                    kind: .app(.init(path: url.path, bundleIdentifier: Bundle(url: url)?.bundleIdentifier)))
            }
            if isChanging, let first = chosen.first {
                library.replace(first)
            } else {
                library.add(chosen.filter { thing in
                    guard case .app(let app) = thing.kind else { return false }
                    return !library.contents.containsApp(path: app.path, bundleIdentifier: app.bundleIdentifier)
                })
            }
            dismiss()
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(panel.runModal())
        }
    }
}

/// Finding what is on the Mac for the Add sheet, when it opens. The rules for what is kept are
/// in `SimplerMacCore` (`AppsMenuAppIndex`, `SettingsPageIndex`, `WebPageNaming`).
///
/// The apps are found by reading the three application folders and one level of folders inside
/// them, not with a Spotlight query: the folders are known and few, reading them takes a
/// moment, and it works on a Mac where Spotlight is off or still indexing, which a Mac just set
/// up for someone often is. A Spotlight query would also find apps on disk images and in
/// Downloads, which would have to be filtered back out.
enum AppsMenuIndexing {
    static func apps() async -> [IndexedApp] {
        await Task.detached(priority: .userInitiated) {
            let files = FileManager.default
            var found: [IndexedApp] = []
            func add(_ url: URL) {
                let bundle = Bundle(url: url)
                found.append(IndexedApp(
                    name: AppsMenuOpener.displayName(of: url), path: url.path, bundleIdentifier: bundle?.bundleIdentifier))
            }
            let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
            for folder in AppsMenuAppIndex.folders(home: NSHomeDirectory()) {
                let root = URL(filePath: folder, directoryHint: .isDirectory)
                guard let entries = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) else { continue }
                for entry in entries {
                    let name = entry.lastPathComponent
                    if AppsMenuAppIndex.isApp(fileName: name) {
                        add(entry)
                        continue
                    }
                    let values = try? entry.resourceValues(forKeys: Set(keys))
                    guard AppsMenuAppIndex.isFolderToSearch(
                        fileName: name, isDirectory: values?.isDirectory ?? false, isPackage: values?.isPackage ?? false),
                          let inner = try? files.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil)
                    else { continue }
                    for app in inner where AppsMenuAppIndex.isApp(fileName: app.lastPathComponent) {
                        add(app)
                    }
                }
            }
            return AppsMenuAppIndex.listed(found)
        }.value
    }

    static func settingsPages() async -> [IndexedSettingsPage] {
        await Task.detached(priority: .userInitiated) {
            let folder = URL(filePath: SettingsPageIndex.folder, directoryHint: .isDirectory)
            let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            var found: [IndexedSettingsPage] = []
            for entry in entries where entry.pathExtension == "appex" {
                guard let bundle = Bundle(url: entry), let info = bundle.infoDictionary else { continue }
                let localized = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                if let page = SettingsPageIndex.page(info: info, localizedName: localized) {
                    found.append(page)
                }
            }
            return SettingsPageIndex.listed(found)
        }.value
    }

    /// A web page's title, read from the start of the page, or nil after a few seconds.
    static func title(of url: URL) async -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = WebPageNaming.titleTimeout
        configuration.timeoutIntervalForResource = WebPageNaming.titleTimeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.mimeType?.contains("html") ?? false
        else { return nil }
        return WebPageNaming.title(fromHTML: String(decoding: data.prefix(512_000), as: UTF8.self))
    }
}
