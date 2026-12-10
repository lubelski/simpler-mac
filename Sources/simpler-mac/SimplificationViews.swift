import AppKit
import SimplerMacCore
import SwiftUI

/// Says plainly in the menu panel that Simpler Mac needs the person's permission, and sends
/// them to Settings, System Access, which explains it and has the button that asks. Shown
/// only while a simplification waits for it.
struct SystemAccessNeededCallout: View {
    /// Opens Settings at System Access and starts the guided grant.
    let showSystemAccess: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Simpler Mac needs your permission")
                    .font(.body.weight(.semibold))
            } icon: {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.orange)
            }
            Text("Until you give it, some of the simplifications you turned on can’t work. It takes a minute, and Simpler Mac shows you where to click.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Show Me How…", action: showSystemAccess)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
    }
}

/// The menu bar item: the app icon's switch, on while a simplification is working and off
/// while nothing is, drawn as a template so the menu bar colors it. See `MenuBarIconDrawing`.
enum MenuBarIcon {
    static func image(isOn: Bool) -> NSImage {
        let image = NSImage(size: MenuBarIconDrawing.size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            MenuBarIconDrawing.draw(in: context, isOn: isOn)
            return true
        }
        image.isTemplate = true
        return image
    }
}
