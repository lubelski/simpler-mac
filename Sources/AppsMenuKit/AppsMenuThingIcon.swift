import AppKit
import SimplerMacCore
import SwiftUI

/// A thing's icon, as the panel and Settings show it.
///
/// - An app: its own icon.
/// - A web page: the site's picture on a white tile, or the name's first letter on a plain
///   tile while it has none, with a small badge of the browser it opens in at the lower right.
///   The site leads, since the person looks for "my bank", not for a browser.
/// - A page of System Settings: the System Settings icon, with a small badge for the page.
public struct AppsMenuThingIcon: View {
    let thing: AppsMenuThing
    let size: CGFloat
    let storage: AppsMenuStorage
    /// Changes when a web page's picture arrives, so the icon reads it again.
    let pictureVersion: Int

    public init(thing: AppsMenuThing, size: CGFloat, storage: AppsMenuStorage, pictureVersion: Int = 0) {
        self.thing = thing
        self.size = size
        self.storage = storage
        self.pictureVersion = pictureVersion
    }

    public var body: some View {
        Group {
            switch thing.kind {
            case .app(let app):
                Image(nsImage: Self.appIcon(app))
                    .resizable()
                    .interpolation(.high)
            case .webPage(let page):
                webPageTile
                    .overlay(alignment: .bottomTrailing) {
                        badge {
                            Image(nsImage: Self.browserIcon(page.browserBundleIdentifier))
                                .resizable()
                                .interpolation(.high)
                        }
                    }
            case .settingsPage(let page):
                Image(nsImage: NSWorkspace.shared.icon(forFile: AppsMenuOpener.systemSettingsURL.path))
                    .resizable()
                    .interpolation(.high)
                    .overlay(alignment: .bottomTrailing) {
                        badge {
                            RoundedRectangle(cornerRadius: size * 0.09)
                                .fill(Color.accentColor.gradient)
                                .overlay {
                                    Image(systemName: page.symbolName)
                                        .font(.system(size: size * 0.2, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                        }
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The tile a web page sits on, with the site's picture or the name's first letter.
    @ViewBuilder private var webPageTile: some View {
        let corner = size * 0.225
        let inset = size * 0.08
        let tile = RoundedRectangle(cornerRadius: corner - inset, style: .continuous)
        if let picture = storage.picture(for: thing.id) {
            tile.fill(Color.white)
                .overlay {
                    Image(nsImage: picture)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(size * 0.14)
                }
                .overlay { tile.strokeBorder(Color.black.opacity(0.1), lineWidth: max(0.5, size / 112)) }
                .padding(inset)
                .id(pictureVersion)
        } else {
            tile.fill(Color(white: 0.9))
                .overlay {
                    Text(thing.initial)
                        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(white: 0.42))
                }
                .overlay { tile.strokeBorder(Color.black.opacity(0.08), lineWidth: max(0.5, size / 112)) }
                .padding(inset)
                .id(pictureVersion)
        }
    }

    /// A small badge at the lower right, about two fifths of the icon.
    private func badge(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: size * 0.42, height: size * 0.42)
            .shadow(color: .black.opacity(0.2), radius: size * 0.02, y: size * 0.01)
    }

    static func appIcon(_ app: AppsMenuThing.App) -> NSImage {
        if let url = AppsMenuOpener.appURL(app) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }

    static func browserIcon(_ bundleIdentifier: String) -> NSImage {
        if let url = AppsMenuOpener.appURL(bundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "globe", accessibilityDescription: nil) ?? NSImage()
    }
}
