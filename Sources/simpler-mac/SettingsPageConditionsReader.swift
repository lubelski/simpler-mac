import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import SimplerMacCore

/// Finds what this Mac is like, for the System Settings pages that depend on it: whether it has
/// a battery or a CD or DVD drive, and whether the person is the guest user. Each check only
/// reads; none shows anything or asks for anything. The rules that use the answers are in
/// `SettingsPageIndex.showing`.
///
/// Whether a mouse or a trackpad is connected, and whether the Mac has Touch ID, are not
/// checked, so the Mouse, Trackpad and Touch ID & Password pages stay in the list as before
/// (see the README). For Touch ID, `LAContext.biometryType` was tried: it said Touch ID on a
/// Mac mini with no Touch ID keyboard listed and no finger set up, so it is not the same
/// answer System Settings goes by.
enum SettingsPageConditionsReader {
    static func current() -> SettingsPageConditions {
        SettingsPageConditions(
            facts: [
                SettingsPageConditions.Fact.battery: hasBattery(),
                SettingsPageConditions.Fact.opticalDrive: hasOpticalDrive(),
                SettingsPageConditions.Fact.guest: NSUserName() == "Guest",
            ],
            preference: { domain, key in
                guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else { return nil }
                if let bool = value as? Bool { return bool }
                if let number = value as? NSNumber { return number.boolValue }
                if let text = value as? String { return ["yes", "true", "1"].contains(text.lowercased()) }
                return nil
            })
    }

    /// Whether the Mac has a battery of its own, from the power sources the system reports. A
    /// battery in a UPS does not count.
    static func hasBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return sources.contains { source in
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            else { return false }
            return description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }

    /// Whether a CD, DVD or Blu-ray drive is attached, built in or not, from the drives the
    /// system's storage drivers have found.
    static func hasOpticalDrive() -> Bool {
        ["IOCDBlockStorageDevice", "IODVDBlockStorageDevice", "IOBDBlockStorageDevice"].contains { className in
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
            else { return false }
            defer { IOObjectRelease(iterator) }
            let first = IOIteratorNext(iterator)
            guard first != 0 else { return false }
            IOObjectRelease(first)
            return true
        }
    }
}
