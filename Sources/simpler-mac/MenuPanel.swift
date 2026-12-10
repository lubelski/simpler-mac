import AppKit
import SimplerMacCore
import SwiftUI

/// The panel that opens from the menu bar item: one line that says how many simplifications
/// are on, and the way to Settings and updates. The switches are in Settings, since a
/// simplification is set once and left alone. While system access is missing, the panel says
/// so first and sends the person to Settings, System Access.
struct MenuPanel: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppName.display)
                .font(.headline)
            if model.simplifications.needsPermission {
                SystemAccessNeededCallout {
                    // Opens System Access and starts the guided grant from there.
                    show(.systemAccess)
                    model.accessHelper.start(showSettings: { openSettings() })
                }
            }
            Text(model.simplifications.panelStatusLine)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            VStack(spacing: 0) {
                PanelButton(title: "Settings…") {
                    show(nil)
                }
                if model.updater.isAvailable {
                    PanelButton(title: "Check for Updates…") {
                        dismiss()
                        NSApp.activate()
                        model.updater.checkForUpdates()
                    }
                    .disabled(!model.updater.canCheck)
                }
                PanelButton(title: "Quit \(AppName.display)") {
                    NSApp.terminate(nil)
                }
            }
            .padding(.horizontal, -8)
        }
        .padding(16)
        .frame(width: 340)
    }

    /// Opens Settings, at `section` if given, else where the person left it.
    private func show(_ section: SettingsSection?) {
        if let section {
            // Settings reads its section from this preference, and follows it when it changes.
            UserDefaults.standard.set(section.rawValue, forKey: SettingsRootView.selectedSectionKey)
        }
        dismiss()
        // An accessory app is not active, so its window would open behind the app in front.
        // The person asked for it, so bring the app forward.
        NSApp.activate()
        openSettings()
    }
}

/// A full-width row that acts like a menu item, highlighted under the pointer.
private struct PanelButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? .primary : .secondary)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering && isEnabled ? Color.primary.opacity(0.1) : .clear))
        .onHover { hovering = $0 }
    }
}
