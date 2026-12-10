import AppKit
import Observation
import SimplerMacCore
import SwiftUI

/// What the open panel holds: the things, the search text, and the one highlight, which
/// Return opens. The Apps Menu app hands it each key as it arrives (`handleKeyDown`), before
/// the search field sees it. The rules are in `SimplerMacCore`: `AppsMenuPanelKey` for what a
/// key does, `AppsMenuHighlight` for where the highlight goes.
@MainActor
@Observable
public final class AppsMenuPanelModel {
    public let contents: AppsMenuContents
    /// The search text. A change highlights the first match, or nothing when it is cleared.
    public var query: String {
        didSet {
            guard query != oldValue else { return }
            highlightedID = AppsMenuHighlight.afterSearch(query: query, matchCount: shown.count).map { shown[$0].id }
        }
    }
    /// The highlighted thing, or nil.
    public private(set) var highlightedID: UUID?
    @ObservationIgnored weak var searchField: AppsMenuSearchField.Field?
    @ObservationIgnored private let openThing: (AppsMenuThing) -> Void
    @ObservationIgnored private let closePanel: () -> Void

    /// - Parameters:
    ///   - highlighted: the index of the thing to highlight among those shown, for renders.
    ///   - open: opens a thing and closes the panel.
    ///   - close: closes the panel without opening anything.
    public init(
        contents: AppsMenuContents, query: String = "", highlighted: Int? = nil,
        open: @escaping (AppsMenuThing) -> Void, close: @escaping () -> Void
    ) {
        self.contents = contents
        self.query = query
        openThing = open
        closePanel = close
        let shown = AppsMenuSections.shown(contents, query: query).flatMap(\.things)
        let index = highlighted ?? AppsMenuHighlight.afterSearch(query: query, matchCount: shown.count)
        highlightedID = index.flatMap { shown.indices.contains($0) ? shown[$0].id : nil }
    }

    /// What the panel shows: the sections with their headings, or a search's matches as one
    /// run. See `AppsMenuSections.shown`.
    public var shownGroups: [AppsMenuSections.Group] { AppsMenuSections.shown(contents, query: query) }

    /// The things shown, in order, across the groups.
    public var shown: [AppsMenuThing] { shownGroups.flatMap(\.things) }

    /// The panel's size, the same for every search. See `AppsMenuPanelSize`.
    public var size: CGSize { AppsMenuPanelSize.size(for: contents) }

    private var highlightedIndex: Int? {
        guard let highlightedID else { return nil }
        return shown.firstIndex { $0.id == highlightedID }
    }

    /// Highlights a thing, as the pointer moving over it does.
    func highlight(_ thing: AppsMenuThing) {
        highlightedID = thing.id
    }

    func open(_ thing: AppsMenuThing) { openThing(thing) }

    func openHighlighted() {
        guard let index = highlightedIndex else { return }
        openThing(shown[index])
    }

    func close() { closePanel() }

    /// Handles a key that arrives while the panel is open. True when the panel used it up;
    /// false leaves it to the window, which hands it to whatever has the keyboard focus.
    public func handleKeyDown(_ event: NSEvent) -> Bool {
        let editor = searchField?.currentEditor() as? NSTextView
        let focused = editor != nil && searchField?.window?.firstResponder === editor
        let textIsEmpty = (searchField?.stringValue ?? query).isEmpty
        let action = AppsMenuPanelKey.action(
            keyCode: event.keyCode, characters: event.characters,
            hasCommandOrControl: !event.modifierFlags.intersection([.command, .control]).isEmpty,
            isComposing: focused && (editor?.hasMarkedText() ?? false),
            searchFieldFocused: focused, searchTextIsEmpty: textIsEmpty)
        switch action {
        case .close:
            close()
            return true
        case .openHighlighted:
            openHighlighted()
            return true
        case .move(let arrow):
            let groups = shownGroups
            let shown = groups.flatMap(\.things)
            let layout = AppsMenuHighlight.arrowLayout(panel: contents.layout, typingInSearch: focused && !textIsEmpty)
            if let index = AppsMenuHighlight.moved(
                from: highlightedIndex, arrow: arrow, groupSizes: groups.map(\.things.count), layout: layout) {
                highlightedID = shown[index].id
            }
            return true
        case .startSearch:
            // The focus moves into the field, and the key goes on to it as its first letter.
            searchField?.focus()
            return false
        case .pass:
            return false
        }
    }
}

/// The panel the Apps Menu opens from the Dock: a small search field at the top, and the things
/// in the menu as a grid of four across or as a list.
///
/// It only opens things. Nothing in it can be dragged, removed, renamed or reordered, and it
/// has no right-click menu: the things are chosen in Simpler Mac's Settings. The panel keeps
/// one size while the search filters, so nothing jumps while the person types. The search
/// field does not have the focus when the panel opens; typing a letter, or a click in it, moves
/// the focus there. The arrow keys move the highlight, and Return opens the highlighted thing.
public struct AppsMenuPanelView: View {
    @Bindable var model: AppsMenuPanelModel
    let storage: AppsMenuStorage

    public init(model: AppsMenuPanelModel, storage: AppsMenuStorage) {
        self.model = model
        self.storage = storage
    }

    public var body: some View {
        let groups = model.shownGroups
        VStack(spacing: 0) {
            if model.contents.things.isEmpty {
                Text(AppsMenuWords.panelEmpty)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AppsMenuSearchField(model: model)
                    // The field's own height, centered in the band, so its bezel is not stretched.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 28)
                    .padding(.horizontal, AppsMenuPanelSize.padding)
                    .padding(.top, AppsMenuPanelSize.padding)
                    .padding(.bottom, AppsMenuPanelSize.searchBand - 28)
                if groups.isEmpty {
                    Text(AppsMenuWords.nothingMatches(model.query))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            things(groups)
                        }
                        .scrollIndicators(.automatic)
                        .onChange(of: model.highlightedID) { _, id in
                            // Keep the highlighted thing in view as the arrows move it.
                            if let id { proxy.scrollTo(id) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                Color.clear.frame(height: AppsMenuPanelSize.padding)
            }
        }
        .frame(width: model.size.width, height: model.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        }
    }

    /// The things, under their sections' headings. Headings are words only: they cannot be
    /// clicked, and the arrow keys pass over them.
    @ViewBuilder private func things(_ groups: [AppsMenuSections.Group]) -> some View {
        switch model.contents.layout {
        case .grid:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    if let title = group.title { heading(title).padding(.leading, 8) }
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(AppsMenuPanelSize.gridTile.width), spacing: 0),
                                       count: AppsMenuPanelSize.gridColumns),
                        alignment: .leading, spacing: 0
                    ) {
                        ForEach(group.things) { thing in tile(thing, .grid).id(thing.id) }
                    }
                }
            }
            .padding(.horizontal, AppsMenuPanelSize.padding)
        case .list:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    if let title = group.title { heading(title).padding(.leading, 8) }
                    ForEach(group.things) { thing in tile(thing, .list).id(thing.id) }
                }
            }
            .padding(.horizontal, AppsMenuPanelSize.padding - 6)
        }
    }

    private func heading(_ title: String) -> some View {
        AppsMenuSectionHeading(title: title)
            .frame(height: AppsMenuPanelSize.headingHeight, alignment: .bottomLeading)
    }

    private func tile(_ thing: AppsMenuThing, _ layout: AppsMenuLayout) -> some View {
        AppsMenuPanelTile(
            thing: thing, storage: storage, layout: layout, isHighlighted: model.highlightedID == thing.id,
            hover: { model.highlight(thing) }, action: { model.open(thing) })
    }
}

/// A name under its icon in a grid: one line or two, centered, at the font's own size, cut in
/// the middle of the second line when it is longer still (`AppsMenuGridName`). It always takes
/// the height of two lines, so the icons in a row line up and nothing moves when a name
/// changes. The panel and the Settings page draw names this way.
public struct AppsMenuGridNameLabel: View {
    let name: String
    let font: NSFont
    let width: CGFloat

    /// - Parameter width: the narrowest the label can be. The lines are worked out for it.
    public init(name: String, font: NSFont, width: CGFloat) {
        self.name = name
        self.font = font
        self.width = width
    }

    /// The lines for a name in this font and width. A point is kept spare, so the text system
    /// never wraps a line the rule says fits.
    public static func lines(_ name: String, font: NSFont, width: CGFloat) -> AppsMenuGridName.Lines {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        return AppsMenuGridName.lines(name, width: width - 1) { ceil(($0 as NSString).size(withAttributes: attributes).width) }
    }

    public var body: some View {
        let lines = Self.lines(name, font: font, width: width)
        ZStack(alignment: .top) {
            // Two lines' room, drawn by the same text system, whatever the name takes.
            Text("X\nX").hidden().accessibilityHidden(true)
            Text(lines.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Font(font))
        .frame(width: width)
        .accessibilityLabel(name)
    }
}

extension View {
    /// Shows `name` as a plain tooltip when the view cuts it, and nothing otherwise.
    @ViewBuilder public func fullNameOnHover(_ name: String, when isCut: Bool) -> some View {
        if isCut { help(name) } else { self }
    }
}

/// A section's name over its things: small, grey, and not a control. The panel and the
/// Settings page draw it the same way.
public struct AppsMenuSectionHeading: View {
    let title: String

    public init(title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One thing in the panel: a button with the icon and the name, tinted while it is the
/// highlighted thing, which the pointer moving over it also makes it.
struct AppsMenuPanelTile: View {
    let thing: AppsMenuThing
    let storage: AppsMenuStorage
    let layout: AppsMenuLayout
    let isHighlighted: Bool
    let hover: () -> Void
    let action: () -> Void

    /// Whether the grid cuts the name, so hovering shows it whole.
    private var isNameCut: Bool {
        layout == .grid && AppsMenuGridNameLabel.lines(
            thing.name, font: .systemFont(ofSize: 12), width: AppsMenuPanelSize.gridLabelWidth).isCut
    }

    var body: some View {
        Button(action: action) {
            switch layout {
            case .grid:
                VStack(spacing: 6) {
                    AppsMenuThingIcon(thing: thing, size: AppsMenuPanelSize.gridIcon, storage: storage)
                    AppsMenuGridNameLabel(name: thing.name, font: .systemFont(ofSize: 12), width: AppsMenuPanelSize.gridLabelWidth)
                }
                .frame(width: AppsMenuPanelSize.gridTile.width - 4, height: AppsMenuPanelSize.gridTile.height - 4)
                .contentShape(Rectangle())
            case .list:
                HStack(spacing: 10) {
                    AppsMenuThingIcon(thing: thing, size: 24, storage: storage)
                    Text(thing.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .frame(height: AppsMenuPanelSize.listRowHeight - 4)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? Color.accentColor.opacity(0.18) : .clear))
        .padding(2)
        .onHover { if $0 { hover() } }
        .fullNameOnHover(thing.name, when: isNameCut)
        .accessibilityLabel(thing.name)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// The platform's search field. It does not take the keyboard focus when the panel opens, so
/// it shows no focus ring then: it takes it from a click in it, or when typing starts a search
/// (`focus()`). Its delegate also closes the panel on Escape and opens the highlighted thing on
/// Return, in case a key reaches it before the panel's own handling.
struct AppsMenuSearchField: NSViewRepresentable {
    let model: AppsMenuPanelModel

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search"
        field.delegate = context.coordinator
        field.stringValue = model.query
        field.focusRingType = .default
        field.sendsWholeSearchString = false
        model.searchField = field
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.model = model
        model.searchField = field
        if field.stringValue != model.query { field.stringValue = model.query }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var model: AppsMenuPanelModel
        init(model: AppsMenuPanelModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            model.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                model.openHighlighted()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                model.close()
                return true
            default:
                return false
            }
        }
    }

    final class Field: NSSearchField {
        /// Set once the person has asked for the field, by typing or clicking.
        private var focusAllowed = false

        /// The field refuses the focus the window or SwiftUI would give it on its own when the
        /// panel opens, and takes it from a click.
        override var acceptsFirstResponder: Bool {
            focusAllowed || NSApp.currentEvent?.type == .leftMouseDown
        }

        override func mouseDown(with event: NSEvent) {
            focusAllowed = true
            super.mouseDown(with: event)
        }

        /// Moves the keyboard focus here, for a search started by typing.
        func focus() {
            focusAllowed = true
            window?.makeFirstResponder(self)
        }

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { focusAllowed = true }
            // No inline predictions: they suggest words from outside the menu, and the text
            // input system keeps an Escape to dismiss one.
            (currentEditor() as? NSTextView)?.inlinePredictionType = .no
            return became
        }
    }
}
