import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import SimplerMacCore

/// Finds what this Mac is like, for the System Settings pages that depend on it: whether it has
/// a battery, a CD or DVD drive, or a trackpad, and whether the person is the guest user. Each
/// check only reads; none shows anything or asks for anything. The rules that use the answers
/// are in `SettingsPageIndex.showing`.
///
/// Whether a mouse is connected, and whether the Mac has Touch ID, are not checked, so the
/// Mouse and Touch ID & Password pages stay in the list as before (see the README). For Touch ID, `LAContext.biometryType` was tried: it said Touch ID on a
/// Mac mini with no Touch ID keyboard listed and no finger set up, so it is not the same
/// answer System Settings goes by.
enum SettingsPageConditionsReader {
    static func current() -> SettingsPageConditions {
        let battery = hasBattery()
        return SettingsPageConditions(
            facts: [
                SettingsPageConditions.Fact.battery: battery,
                SettingsPageConditions.Fact.opticalDrive: hasOpticalDrive(),
                SettingsPageConditions.Fact.trackpad: SettingsPageConditions.hasTrackpad(
                    hasBattery: battery, devicesMarkedTrackpad: devicesMarkedTrackpad(), hidUsagePairs: hidUsagePairs()),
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

    /// How many devices in the I/O Registry the system's drivers mark as a trackpad. Reading the
    /// registry asks for nothing; Input Monitoring is only for receiving a device's input.
    static func devicesMarkedTrackpad() -> Int {
        let marks: [[String: Any]] = [
            ["HIDDefaultBehavior": "Trackpad"], ["Accessory Category": "Trackpad"], ["TrackpadEmbedded": true],
        ]
        return marks.reduce(0) { total, property in
            total + count(matching: [kIOPropertyMatchKey as String: property])
        }
    }

    /// The usage pairs every HID device in the I/O Registry says it has.
    static func hidUsagePairs() -> [(page: Int, usage: Int)] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var pairs: [(page: Int, usage: Int)] = []
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            let value = IORegistryEntryCreateCFProperty(device, "DeviceUsagePairs" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
            for pair in value as? [[String: Any]] ?? [] {
                if let page = (pair["DeviceUsagePage"] as? NSNumber)?.intValue, let usage = (pair["DeviceUsage"] as? NSNumber)?.intValue {
                    pairs.append((page, usage))
                }
            }
        }
        return pairs
    }

    private static func count(matching: [String: Any]) -> Int {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching as CFDictionary, &iterator) == KERN_SUCCESS
        else { return 0 }
        defer { IOObjectRelease(iterator) }
        var found = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            found += 1
            IOObjectRelease(service)
        }
        return found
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
