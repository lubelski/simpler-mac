import AppKit
import Foundation
import SimplerMacCore

/// Where the Apps Menu's list lives: one JSON file, and a folder of the pictures fetched for
/// web pages, in `~/Library/Application Support/dev.lubelski.simpler-mac/Apps Menu/`.
///
/// Simpler Mac and the Apps Menu app have different bundle IDs, so their `UserDefaults` are
/// two different places. Neither app is sandboxed, so both reach the same Application Support
/// folder, and a plain file there is one store both read. Settings writes it whole, atomically;
/// the panel reads it each time it opens, so a change in Settings shows on the next click.
public struct AppsMenuStorage: Sendable {
    /// The folder, or nil for a list kept only in memory, as renders use.
    public let folder: URL?

    public init(folder: URL?) {
        self.folder = folder
    }

    /// The real place, shared by both apps.
    public static var standard: AppsMenuStorage {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(filePath: NSHomeDirectory()).appending(path: "Library/Application Support")
        return AppsMenuStorage(folder: support.appending(path: "dev.lubelski.simpler-mac/Apps Menu", directoryHint: .isDirectory))
    }

    /// Nothing on disk: loads empty and saves nowhere.
    public static let inMemory = AppsMenuStorage(folder: nil)

    public var fileURL: URL? { folder?.appending(path: "apps-menu.json") }
    public var picturesFolder: URL? { folder?.appending(path: "Site Pictures", directoryHint: .isDirectory) }

    /// The file a web page's picture is kept in, whether or not it exists.
    public func pictureURL(for id: UUID) -> URL? {
        picturesFolder?.appending(path: "\(id.uuidString).png")
    }

    /// The web page's picture, if one was fetched and kept.
    public func picture(for id: UUID) -> NSImage? {
        guard let url = pictureURL(for: id), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return NSImage(contentsOf: url)
    }

    /// The list as saved, or empty.
    public func load() -> AppsMenuContents {
        guard let url = fileURL else { return .empty }
        return AppsMenuContents.decoded(from: try? Data(contentsOf: url))
    }

    /// Saves the whole list.
    public func save(_ contents: AppsMenuContents) throws {
        guard let url = fileURL else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.encoded().write(to: url, options: .atomic)
    }

    /// Keeps a picture for a web page, as PNG.
    public func savePicture(_ png: Data, for id: UUID) throws {
        guard let url = pictureURL(for: id), let folder = picturesFolder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png.write(to: url, options: .atomic)
    }

    /// Forgets a web page's picture, if it had one.
    public func removePicture(for id: UUID) {
        guard let url = pictureURL(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
