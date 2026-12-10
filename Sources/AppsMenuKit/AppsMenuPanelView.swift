import AppKit
import SimplerMacCore
import SwiftUI

/// The panel the Apps Menu opens from the Dock: a small search field at the top, and the things
/// in the menu as a grid of four across or as a list.
///
/// It only opens things. Nothing in it can be dragged, removed, renamed or reordered, and it
/// has no right-click menu: the things are chosen in Simpler Mac's Settings. The panel keeps
/// one size while the search filters, so nothing jumps while the person types.
public struct AppsMenuPanelView: View {
    let contents: AppsMenuContents
    let storage: AppsMenuStorage
    /// Opens a thing and closes the panel.
    let open: (AppsMenuThing) -> Void
    /// Closes the panel, for Escape.
    let close: () -> Void
    /// Whether the search field takes the keyboard focus when it appears. Renders say no.
    let focusesSearch: Bool
    @State private var query: String

    public init(
        contents: AppsMenuContents, storage: AppsMenuStorage, query: String = "", focusesSearch: Bool = true,
        open: @escaping (AppsMenuThing) -> Void, close: @escaping () -> Void
    ) {
        self.contents = contents
        self.storage = storage
        self.focusesSearch = focusesSearch
        self.open = open
        self.close = close
        _query = State(initialValue: query)
    }

    /// The panel's size, the same for every search. See `AppsMenuPanelSize`.
    public var size: CGSize {
        AppsMenuPanelSize.size(count: contents.things.count, layout: contents.layout)
    }

    public var body: some View {
        let matches = AppsMenuFilter.matches(contents.things, query: query)
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(spacing: 0) {
            if contents.things.isEmpty {
                Text(AppsMenuWords.panelEmpty)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AppsMenuSearchField(
                    text: $query, takesFocus: focusesSearch,
                    onReturn: {
                        if let first = AppsMenuFilter.firstMatch(contents.things, query: query) { open(first) }
                    },
                    onEscape: close)
                    // The field's own height, centered in the band, so its bezel is not stretched.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 28)
                    .padding(.horizontal, AppsMenuPanelSize.padding)
                    .padding(.top, AppsMenuPanelSize.padding)
                    .padding(.bottom, AppsMenuPanelSize.searchBand - 28)
                if matches.isEmpty {
                    Text(AppsMenuWords.nothingMatches(query))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        things(matches, highlightFirst: searching)
                    }
                    .scrollIndicators(.automatic)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                Color.clear.frame(height: AppsMenuPanelSize.padding)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        }
    }

    @ViewBuilder private func things(_ shown: [AppsMenuThing], highlightFirst: Bool) -> some View {
        switch contents.layout {
        case .grid:
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(AppsMenuPanelSize.gridTile.width), spacing: 0),
                               count: AppsMenuPanelSize.gridColumns),
                alignment: .leading, spacing: 0
            ) {
                ForEach(shown) { thing in
                    AppsMenuPanelTile(
                        thing: thing, storage: storage, layout: .grid,
                        isFirstMatch: highlightFirst && thing.id == shown.first?.id) { open(thing) }
                }
            }
            .padding(.horizontal, AppsMenuPanelSize.padding)
        case .list:
            VStack(spacing: 0) {
                ForEach(shown) { thing in
                    AppsMenuPanelTile(
                        thing: thing, storage: storage, layout: .list,
                        isFirstMatch: highlightFirst && thing.id == shown.first?.id) { open(thing) }
                }
            }
            .padding(.horizontal, AppsMenuPanelSize.padding - 6)
        }
    }
}

/// One thing in the panel: a button with the icon and the name, highlighted under the pointer,
/// and while it is what Return would open.
struct AppsMenuPanelTile: View {
    let thing: AppsMenuThing
    let storage: AppsMenuStorage
    let layout: AppsMenuLayout
    let isFirstMatch: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            switch layout {
            case .grid:
                VStack(spacing: 4) {
                    AppsMenuThingIcon(thing: thing, size: 56, storage: storage)
                    Text(thing.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 4)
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
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isFirstMatch ? Color.accentColor.opacity(0.18) : hovering ? Color.primary.opacity(0.08) : .clear))
        .padding(2)
        .onHover { hovering = $0 }
        .help(thing.name)
        .accessibilityLabel(thing.name)
    }
}

/// The platform's search field, which takes the keyboard focus when it appears. Return opens
/// the first match and Escape closes the panel.
struct AppsMenuSearchField: NSViewRepresentable {
    @Binding var text: String
    let takesFocus: Bool
    let onReturn: () -> Void
    let onEscape: () -> Void

    func makeNSView(context: Context) -> FocusingSearchField {
        let field = FocusingSearchField()
        field.takesFocus = takesFocus
        field.placeholderString = "Search"
        field.delegate = context.coordinator
        field.stringValue = text
        field.focusRingType = .default
        field.sendsWholeSearchString = false
        return field
    }

    func updateNSView(_ field: FocusingSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: AppsMenuSearchField
        init(parent: AppsMenuSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onReturn()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
                return true
            default:
                return false
            }
        }
    }

    final class FocusingSearchField: NSSearchField {
        var takesFocus = true

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            // No inline predictions: they suggest words from outside the menu, and the text
            // input system keeps an Escape to dismiss one, which left the panel open.
            (currentEditor() as? NSTextView)?.inlinePredictionType = .no
            return became
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard takesFocus, let window else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window.makeFirstResponder(self)
            }
        }
    }
}
