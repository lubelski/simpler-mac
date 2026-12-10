import AppKit
import SimplerMacCore
import ServiceManagement
import SwiftUI

/// A page of the Settings window, as the sidebar lists it.
///
/// The sidebar has three headings: General (General, System Access), Simplifications (one
/// page for each simplification in `SimplificationRegistry`, in its order), and Other
/// (Debugging). Debugging is always last. The raw value is stored as the page the window last
/// showed: a simplification's page is `simplification.<id>`. A stored value that names no page,
/// such as a simplification that is gone, falls back to General.
enum SettingsSection: Hashable, Identifiable, RawRepresentable {
    case general
    case systemAccess
    case simplification(String)
    case debugging

    /// The pages under the General heading, in order.
    static let generalPages: [SettingsSection] = [.general, .systemAccess]
    /// The pages under the Other heading, in order.
    static let otherPages: [SettingsSection] = [.debugging]

    private static let simplificationPrefix = "simplification."
    /// Until Settings had a page for each simplification, they shared one page, stored as
    /// this. It opens the first simplification's page.
    static let oldSimplificationsValue = "simplifications"

    init?(rawValue: String) {
        switch rawValue {
        case "general": self = .general
        case "systemAccess": self = .systemAccess
        case "debugging": self = .debugging
        default:
            guard rawValue.hasPrefix(Self.simplificationPrefix) else { return nil }
            self = .simplification(String(rawValue.dropFirst(Self.simplificationPrefix.count)))
        }
    }

    var rawValue: String {
        switch self {
        case .general: "general"
        case .systemAccess: "systemAccess"
        case .simplification(let id): Self.simplificationPrefix + id
        case .debugging: "debugging"
        }
    }

    var id: String { rawValue }

    /// The fixed pages' titles. A simplification's page is titled from its info.
    var title: String {
        switch self {
        case .general: "General"
        case .systemAccess: "System Access"
        case .simplification: "Simplification"
        case .debugging: "Debugging"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .systemAccess: "hand.raised"
        case .simplification: "switch.2"
        case .debugging: "ladybug"
        }
    }

    /// The page a stored value opens, given the simplifications there are: General for a value
    /// that names no page.
    static func stored(_ value: String, simplifications: [SimplificationInfo]) -> SettingsSection {
        if value == oldSimplificationsValue, let first = simplifications.first {
            return .simplification(first.id)
        }
        switch SettingsSection(rawValue: value) {
        case .simplification(let id)? where simplifications.contains(where: { $0.id == id }):
            return .simplification(id)
        case .simplification?, nil:
            return .general
        case let page?:
            return page
        }
    }
}

extension EnvironmentValues {
    /// True while `--render-previews` draws a view offscreen. A sidebar list's selection draws
    /// as a black block in a window that was never on screen, so previews draw a stand-in
    /// highlight for the selected row instead.
    @Entry var isRenderingPreview = false
}

extension View {
    /// The stand-in selection highlight `--render-previews` draws. See `isRenderingPreview`.
    func previewSelection(_ selected: Bool, rendering: Bool) -> some View {
        listRowBackground(
            rendering && selected
                ? RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor)).padding(.horizontal, 10)
                : nil)
    }
}

/// The Settings window's content: a fixed-width sidebar of pages under three headings, and
/// the page beside it. The window can be resized down to `minimumSize`, and keeps its size.
struct SettingsRootView: View {
    static let sidebarWidth: CGFloat = 210
    /// The size the window opens at the first time.
    static let size = CGSize(width: 780, height: 600)
    /// The smallest the window can be. Every page, pictures included, still fits its width.
    static let minimumSize = CGSize(width: 640, height: 460)
    static let selectedSectionKey = "SettingsSelectedSection"

    let model: AppModel
    /// Stand-in build details for `--render-previews`, so a render never shows this Mac's
    /// signing team or commit.
    var previewBuild: BuildInfo?
    @AppStorage(Self.selectedSectionKey) private var storedSection: String = SettingsSection.general.rawValue
    @Environment(\.isRenderingPreview) private var rendering
    @Environment(\.openSettings) private var openSettings

    private var section: SettingsSection {
        SettingsSection.stored(storedSection, simplifications: model.simplifications.infos)
    }

    var body: some View {
        // A plain row rather than a split view, so the sidebar keeps its width: it cannot be
        // dragged or collapsed, and there is no sidebar button.
        HStack(spacing: 0) {
            List(selection: Binding<SettingsSection?>(
                get: { rendering ? nil : section },
                set: { if let new = $0 { storedSection = new.rawValue } }
            )) {
                Section("General") {
                    ForEach(SettingsSection.generalPages) { page in
                        row(page, title: page.title, symbolName: page.symbolName)
                    }
                }
                Section("Simplifications") {
                    ForEach(model.simplifications.infos) { info in
                        row(.simplification(info.id), title: info.shortName, symbolName: info.symbolName,
                            state: info.stateText(for: model.simplifications.status(of: info.id)))
                    }
                }
                Section("Other") {
                    ForEach(SettingsSection.otherPages) { page in
                        row(page, title: page.title, symbolName: page.symbolName)
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(width: Self.sidebarWidth)
            Divider()
            detail
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .frame(
            minWidth: Self.minimumSize.width, idealWidth: Self.size.width, maxWidth: .infinity,
            minHeight: Self.minimumSize.height, idealHeight: Self.size.height, maxHeight: .infinity)
        .standardTitleBar()
        .resizableWindow(minimumSize: Self.minimumSize, autosaveName: "SimplerMacSettings")
    }

    /// One sidebar row. A simplification's row has two lines: its short name, and under it
    /// where it stands, in its own words. It keeps both lines in every state, so a change of
    /// state changes the words and nothing moves. The sidebar's own label style sets the icon
    /// beside the name, at the size the person chose for sidebar icons in System Settings.
    private func row(_ page: SettingsSection, title: String, symbolName: String, state: String? = nil) -> some View {
        // The sidebar draws the selected row's title heavier, which widens it. A weight on the
        // title's own Text overrides that, so the row keeps one weight across hover and
        // selection.
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.regular)
                if let state {
                    Text(state)
                        .font(.subheadline)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: symbolName)
        }
        .lineLimit(1)
        .tag(page)
        .previewSelection(section == page, rendering: rendering)
    }

    @ViewBuilder private var detail: some View {
        switch section {
        case .general: GeneralSettingsView(updater: model.updater)
        case .systemAccess: SystemAccessSettingsView(controller: model.simplifications, helper: model.accessHelper)
        case .simplification(let id):
            if let info = model.simplifications.infos.first(where: { $0.id == id }) {
                SimplificationPageView(info: info, controller: model.simplifications, appsMenu: model.appsMenu) {
                    // Show Me How… leads into the guided grant, from the System Access page.
                    storedSection = SettingsSection.systemAccess.rawValue
                    model.accessHelper.start(showSettings: { openSettings() })
                }
                    // A new page starts at its top, not where the last one was scrolled to.
                    .id(id)
            }
        case .debugging:
            if let previewBuild {
                DebuggingSettingsView(model: model, build: previewBuild)
            } else {
                DebuggingSettingsView(model: model)
            }
        }
    }
}

/// Makes the window it sits in resizable down to a minimum size, and keeps its size and place
/// between openings under `autosaveName`. Its green button zooms the window rather than
/// taking it into full screen, as Block full screen would have it anyway.
private struct ResizableWindow: NSViewRepresentable {
    let minimumSize: CGSize
    let autosaveName: String

    func makeNSView(context: Context) -> NSView {
        let view = WindowView()
        view.minimumSize = minimumSize
        view.autosaveName = autosaveName
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? WindowView)?.apply()
    }

    final class WindowView: NSView {
        var minimumSize: CGSize = .zero
        var autosaveName = ""

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            if !window.styleMask.contains(.resizable) { window.styleMask.insert(.resizable) }
            if window.contentMinSize != minimumSize { window.contentMinSize = minimumSize }
            if !window.collectionBehavior.contains(.fullScreenNone) {
                window.collectionBehavior.remove(.fullScreenPrimary)
                window.collectionBehavior.insert(.fullScreenNone)
            }
            // Setting the name puts back the size and place saved under it, so set it once.
            if window.frameAutosaveName != autosaveName {
                window.setFrameAutosaveName(autosaveName)
            }
        }
    }
}

extension View {
    /// Makes the window resizable down to `minimumSize`, remembering its size. See
    /// `ResizableWindow`.
    func resizableWindow(minimumSize: CGSize, autosaveName: String) -> some View {
        background(ResizableWindow(minimumSize: minimumSize, autosaveName: autosaveName))
    }
}

struct GeneralSettingsView: View {
    let updater: AppUpdater
    /// Shows the Updates group as a release build would, for `--render-previews`.
    var showsUpdatesForPreview = false
    @State private var updatesAutomatically = false
    @AppStorage(GeneralPreference.openAtLoginKey) private var openAtLogin = false
    @State private var loginProblem: String?
    private let build = BuildInfo.current()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $openAtLogin) {
                    Text("Open at login")
                    if let loginProblem {
                        Text(loginProblem)
                    } else {
                        Text("Simpler Mac starts when you log in, so the simplifications you turned on keep working.")
                    }
                }
                // Only the person flipping the switch registers or removes the login item.
                .onChange(of: openAtLogin) { _, on in applyOpenAtLogin(on) }
            }
            // Only a release build updates itself.
            if updater.isAvailable || showsUpdatesForPreview {
                Section {
                    Toggle(isOn: Binding(
                        get: { updatesAutomatically },
                        set: {
                            updatesAutomatically = $0
                            updater.updatesAutomatically = $0
                        })) {
                        Text("Update automatically")
                        Text("Checks about once a day, downloads a newer release, and installs it. Check for Updates is also in the menu bar panel.")
                    }
                    HStack {
                        Spacer()
                        Button("Check for Updates…") { updater.checkForUpdates() }
                            .disabled(!updater.canCheck)
                    }
                } header: {
                    Text("Updates")
                }
            }
            Section {
                LabeledContent("Version", value: "\(build.version) (\(build.build))")
            }
        }
        .formStyle(.grouped)
        .onAppear { updatesAutomatically = showsUpdatesForPreview || updater.updatesAutomatically }
    }

    private func applyOpenAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginProblem = SMAppService.mainApp.status == .requiresApproval
                ? "Allow it in System Settings, General, Login Items."
                : nil
        } catch {
            loginProblem = "Could not change the login item: \(error.localizedDescription)"
        }
    }
}

/// One simplification's page: its icon, name and sentence beside its switch at the top, then
/// what it changes in a few plain sentences, and a picture where one helps. The Apps Menu's
/// page has its list of things there instead. System access has its own page, System Access.
struct SimplificationPageView: View {
    let info: SimplificationInfo
    let controller: SimplificationController
    /// The Apps Menu's things, which its page lists under the switch in place of an
    /// explanation.
    let appsMenu: AppsMenuLibrary
    /// Opens the System Access page and starts the guided grant.
    let showSystemAccess: () -> Void
    /// The Apps Menu's things area: as tall as the window has room for, at least its minimum.
    @State private var thingsHeight = AppsMenuSettingsSections.minimumThingsHeight

    var body: some View {
        let status = controller.status(of: info.id)
        Form {
            Section {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: info.symbolName)
                        .font(.system(size: 20))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.accentColor.gradient))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(info.name)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(info.summary)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle(info.name, isOn: Binding(
                        get: { controller.isEnabled(info.id) },
                        set: { controller.setEnabled(info.id, $0) }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .padding(.vertical, 4)
                if status == .waitingForPermission {
                    HStack {
                        Label(info.stateText(for: status), systemImage: "hourglass")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Show Me How…", action: showSystemAccess)
                    }
                }
            }
            if info.id == AppsMenu.id {
                AppsMenuSettingsSections(library: appsMenu, thingsHeight: thingsHeight)
            } else {
                Section {
                    Text(info.explanation)
                        .fixedSize(horizontal: false, vertical: true)
                    if let picture = info.picture {
                        SimplificationPictureView(picture: picture)
                            .padding(.vertical, 6)
                    }
                }
            }
        }
        .formStyle(.grouped)
        // The Apps Menu's things take the page's free height: the room left below the page's
        // content goes to them, and when the page is taller than the window they shrink back
        // to their minimum before the page scrolls. The rest of the page stays where it is.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
                - geometry.contentSize.height
        } action: { _, spare in
            guard info.id == AppsMenu.id else { return }
            let height = max(AppsMenuSettingsSections.minimumThingsHeight, (thingsHeight + spare).rounded(.down))
            if abs(height - thingsHeight) >= 1 { thingsHeight = height }
        }
    }
}

struct DebuggingSettingsView: View {
    let model: AppModel
    var build = BuildInfo.current()

    var body: some View {
        Form {
            Section("Build") {
                LabeledContent("Version", value: "\(build.version) (\(build.build))")
                LabeledContent("Commit", value: build.commit)
                LabeledContent("Signing") {
                    Text(build.signing).multilineTextAlignment(.trailing)
                }
            }
            Section("Simplifications") {
                LabeledContent("System access", value: model.simplifications.isTrusted ? "Allowed" : "Not allowed")
                ForEach(model.simplifications.infos) { info in
                    LabeledContent(info.name, value: Self.describe(model.simplifications.status(of: info.id)))
                }
            }
            Section("Recent activity") {
                if model.log.entries.isEmpty {
                    Text("Nothing yet. Each time a simplification steps in, it shows here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.log.entries) { entry in
                    LabeledContent {
                        Text(entry.date, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                    } label: {
                        Text(entry.text)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    static func describe(_ status: SimplificationStatus) -> String {
        switch status {
        case .off: "Off"
        case .waitingForPermission: "Waiting for permission"
        case .on: "On"
        }
    }
}
