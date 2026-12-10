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
/// The lists are found when the sheet opens, not kept up to date in the background. The Add
/// button adds everything pending in all three parts, and its number counts it all
/// (`AppsMenuAddPlan`). With a thing to change, the sheet opens on that thing's part, a click
/// picks one row in place of the thing, and the button reads "Change".
///
/// Rows in Apps that share a name each show their folder under the name
/// (`AppsMenuAppLocations`), so two copies of one app can be told apart.
struct AppsMenuAddSheet: View {
    typealias Part = AppsMenuAddPlan.Part

    let library: AppsMenuLibrary
    /// The thing to change, or nil to add.
    let replacing: AppsMenuThing?
    let sources: AppsMenuAddSources
    let dismiss: () -> Void

    @State private var part: Part
    @State private var query: String
    @State private var apps: [IndexedApp]?
    @State private var settingsPages: [IndexedSettingsPage]?
    /// The ticked rows in Apps and in Settings, and whether a thing is being changed.
    @State private var plan: AppsMenuAddPlan
    @State private var address: String
    @State private var name: String
    @State private var browserID: String
    /// The name the sheet put in itself, so it knows which names the person typed.
    @State private var lastFilledName: String?
    @State private var titleTask: Task<Void, Never>?
    private let browsers: [AppsMenuOpener.Browser]

    init(
        library: AppsMenuLibrary, replacing: AppsMenuThing?, sources: AppsMenuAddSources,
        part: Part? = nil, query: String = "", tickedApps: Set<String> = [], tickedSettingsPages: Set<String> = [],
        apps: [IndexedApp]? = nil, settingsPages: [IndexedSettingsPage]? = nil, address: String? = nil,
        name: String? = nil,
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
        _plan = State(initialValue: AppsMenuAddPlan(
            changing: replacing == nil ? nil : initialPart, tickedApps: tickedApps, tickedSettingsPages: tickedSettingsPages))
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
                        .disabled(apps == nil)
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
            let locations = AppsMenuAppLocations.labels(for: apps, home: NSHomeDirectory(), folderName: Self.folderName)
            pickList(
                AppsMenuSheetSearch.matches(apps, query: query, name: \.name), part: .apps, id: \.path,
                isInMenu: { app in
                    library.contents.containsApp(path: app.path, bundleIdentifier: app.bundleIdentifier)
                        && !isReplaced(app: app)
                },
                icon: { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().interpolation(.high)
                },
                name: \.name, detail: { locations[$0.path] })
        } else {
            loading
        }
    }

    @ViewBuilder private var settingsList: some View {
        if let settingsPages {
            pickList(
                AppsMenuSheetSearch.matches(settingsPages, query: query, name: \.name), part: .settings,
                id: \.extensionID,
                isInMenu: { page in
                    library.contents.containsSettingsPage(page.extensionID) && !isReplaced(page: page)
                },
                icon: { page in
                    AppsMenuThingIcon(thing: AppsMenuThing(name: page.name, kind: .settingsPage(page.page)), size: 22, storage: .inMemory)
                },
                name: \.name, detail: { _ in nil })
        } else {
            loading
        }
    }

    /// A folder's name as the Finder shows it, such as "Chrome Apps" for
    /// "Chrome Apps.localized".
    private static func folderName(_ path: String) -> String {
        FileManager.default.fileExists(atPath: path)
            ? FileManager.default.displayName(atPath: path) : AppsMenuAppLocations.defaultFolderName(path)
    }

    private var loading: some View {
        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A searchable list of rows to tick. A row in the menu already is grey and says so. A row
    /// with a detail, such as where an app lives, shows it in a quiet second line.
    private func pickList<Item: Identifiable, IconView: View>(
        _ items: [Item], part: Part, id: KeyPath<Item, String>, isInMenu: @escaping (Item) -> Bool,
        @ViewBuilder icon: @escaping (Item) -> IconView, name: KeyPath<Item, String>,
        detail: @escaping (Item) -> String?
    ) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    let key = item[keyPath: id]
                    let inMenu = isInMenu(item)
                    let isTicked = plan.isTicked(key, in: part)
                    let itemDetail = detail(item)
                    HStack(spacing: 10) {
                        icon(item).frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item[keyPath: name])
                                .lineLimit(1)
                                .foregroundStyle(inMenu ? .secondary : .primary)
                            if let itemDetail {
                                Text(itemDetail)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .foregroundStyle(.secondary)
                            }
                        }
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
                    .padding(.vertical, itemDetail == nil ? 0 : 3)
                    .frame(minHeight: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isTicked ? Color.accentColor.opacity(0.14) : .clear))
                    .opacity(inMenu ? 0.6 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { if !inMenu { plan.tick(key, in: part) } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isTicked ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(4)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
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

    /// The web page as typed, once its address is a web address and it has a browser.
    private var webPageDraft: AppsMenuAddPlan.WebPageDraft? {
        guard let url, let browser = browsers.first(where: { $0.bundleIdentifier == browserID }) ?? browsers.first
        else { return nil }
        return .init(address: url, name: name, browserBundleIdentifier: browser.bundleIdentifier, browserName: browser.name)
    }

    /// Everything the button adds, from all three parts, or the one thing to change to.
    private var pending: [AppsMenuAddPlan.NewThing] {
        var plan = plan
        plan.webPage = webPageDraft
        return plan.newThings(apps: apps ?? [], settingsPages: settingsPages ?? [])
    }

    private var confirmTitle: String { plan.buttonTitle(count: pending.count) }

    private var canConfirm: Bool { !pending.isEmpty }

    private func confirm() {
        let new = pending.map { AppsMenuThing(id: replacing?.id ?? UUID(), name: $0.name, kind: $0.kind) }
        if isChanging, let first = new.first {
            library.replace(first)
        } else {
            library.add(new)
        }
        titleTask?.cancel()
        dismiss()
    }

    /// The standard open panel, for an app outside the application folders. Changing a thing,
    /// the chosen app takes its place at once, and the sheet closes. Adding, several can be
    /// chosen, and each joins the list ticked, so the Add button counts it with the rest; one
    /// already in the menu shows so, and is not ticked.
    private func chooseAnotherApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = !isChanging
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = "Choose"
        panel.message = isChanging
            ? "Choose the app to put in place of “\(replacing!.name)”."
            : "Choose the apps to add to the Apps Menu."
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            let chosen = panel.urls.map { url in
                IndexedApp(name: AppsMenuOpener.displayName(of: url), path: url.path, bundleIdentifier: Bundle(url: url)?.bundleIdentifier)
            }
            if isChanging, let first = chosen.first {
                library.replace(AppsMenuThing(
                    id: replacing?.id ?? UUID(), name: first.name,
                    kind: .app(.init(path: first.path, bundleIdentifier: first.bundleIdentifier))))
                dismiss()
                return
            }
            var list = apps ?? []
            for app in chosen {
                if !list.contains(where: { $0.path == app.path }) { list.append(app) }
                if !library.contents.containsApp(path: app.path, bundleIdentifier: app.bundleIdentifier) {
                    plan.select(app.path, in: .apps)
                }
            }
            apps = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            query = ""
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
            let conditions = SettingsPageConditionsReader.current()
            var found: [IndexedSettingsPage] = []
            for entry in entries where entry.pathExtension == "appex" {
                guard let bundle = Bundle(url: entry), let info = bundle.infoDictionary else { continue }
                let localized = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                // A form's name, such as "Energy", is in the extension's Localizable table.
                let missing = "\u{0}missing"
                let localize: (String) -> String? = { key in
                    let words = bundle.localizedString(forKey: key, value: missing, table: nil)
                    return words == missing ? nil : words
                }
                if let page = SettingsPageIndex.page(
                    info: info, localizedName: localized, localize: localize, conditions: conditions) {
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
