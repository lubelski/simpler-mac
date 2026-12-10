import AppKit
import AppsMenuKit
import Observation
import SimplerMacCore

/// The Apps Menu's list as Settings edits it. Each change is saved at once to the file the Apps
/// Menu app reads (`AppsMenuStorage`), so it shows on the next click on the Dock icon.
///
/// When a web page is added, or its address changes, the site's picture is fetched once and
/// kept beside the list. The panel never fetches anything.
@MainActor
@Observable
final class AppsMenuLibrary {
    @ObservationIgnored let storage: AppsMenuStorage
    @ObservationIgnored private let fetchesPictures: Bool
    private(set) var contents: AppsMenuContents
    /// Goes up each time a site's picture arrives, so the icons read it again.
    private(set) var pictureVersion = 0
    /// Why the last change could not be saved, in plain words, or nil.
    private(set) var problem: String?

    init(storage: AppsMenuStorage, fetchesPictures: Bool) {
        self.storage = storage
        self.fetchesPictures = fetchesPictures
        contents = storage.load()
    }

    /// A list held in memory only, for renders.
    init(previewContents: AppsMenuContents) {
        storage = .inMemory
        fetchesPictures = false
        contents = previewContents
    }

    var things: [AppsMenuThing] { contents.things }

    func setLayout(_ layout: AppsMenuLayout) {
        guard contents.layout != layout else { return }
        contents.layout = layout
        save()
    }

    /// Adds things at the end, in the order given, in no section.
    func add(_ new: [AppsMenuThing]) {
        guard !new.isEmpty else { return }
        contents.add(new)
        save()
        for thing in new { fetchPictureIfWebPage(thing) }
    }

    /// Puts a changed thing back in its place, in its section.
    func replace(_ thing: AppsMenuThing) {
        guard let old = contents.things.first(where: { $0.id == thing.id }) else { return }
        contents.replace(thing)
        save()
        if case .webPage(let before) = old.kind, case .webPage(let after) = thing.kind, before.address == after.address {
            return
        }
        storage.removePicture(for: thing.id)
        pictureVersion += 1
        fetchPictureIfWebPage(thing)
    }

    func remove(_ id: UUID) {
        guard contents.things.contains(where: { $0.id == id }) else { return }
        contents.remove(id)
        storage.removePicture(for: id)
        save()
    }

    /// Sets what a click on an app does: open it, or a new window or tab where it offers one.
    func setWhenClicked(_ id: UUID, to choice: AppsMenuClickChoice) {
        contents.setWhenClicked(id, to: choice)
        save()
    }

    /// Moves a thing into a section, making it if it is new, or out of every section for nil.
    func move(_ id: UUID, toSection name: String?) {
        contents.move(id, toSection: name)
        save()
    }

    func renameSection(_ old: String, to new: String) {
        contents.renameSection(old, to: new)
        save()
    }

    /// Removes a section and keeps its things, in no section, under "Unfiled".
    func removeSection(_ name: String) {
        contents.removeSection(name)
        save()
    }

    /// Makes a section, last, with nothing in it. Returns its name, or nil for a name that
    /// cannot be one.
    @discardableResult
    func addSection(_ name: String) -> String? {
        let added = contents.addSection(name)
        save()
        return added
    }

    func moveSections(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        contents.moveSections(fromOffsets: offsets, toOffset: destination)
        save()
    }

    func moveSection(_ name: String, by step: Int) {
        contents.moveSection(name, by: step)
        save()
    }

    /// Moves a thing dropped on a section, or on "Unfiled". See `AppsMenuSectionDrop`.
    @discardableResult
    func drop(_ id: UUID, onto target: AppsMenuDropTarget) -> Bool {
        guard contents.drop(id, onto: target) else { return false }
        save()
        return true
    }

    private func save() {
        do {
            try storage.save(contents)
            problem = nil
        } catch {
            problem = "The Apps Menu could not be saved: \(error.localizedDescription)"
        }
    }

    private func fetchPictureIfWebPage(_ thing: AppsMenuThing) {
        guard fetchesPictures, case .webPage(let page) = thing.kind, let address = URL(string: page.address) else { return }
        let id = thing.id
        Task {
            guard let png = await SiteIconFetcher.picture(for: address) else { return }
            // The page may have been removed, or its address changed again, while this ran.
            guard let current = contents.things.first(where: { $0.id == id }),
                  case .webPage(let now) = current.kind, now.address == page.address
            else { return }
            try? storage.savePicture(png, for: id)
            pictureVersion += 1
        }
    }
}

/// Fetches a web site's picture: the one its page names, or one where sites keep it by
/// convention, as `SiteIconLinks` orders them. Kept as a 128 by 128 PNG.
enum SiteIconFetcher {
    static let side = 128
    private static let maximumBytes = 2_000_000

    static func picture(for page: URL) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var html: String?
        if let (data, response) = try? await session.data(from: page), data.count <= maximumBytes,
           (response as? HTTPURLResponse)?.mimeType?.contains("html") ?? false {
            html = String(decoding: data, as: UTF8.self)
        }
        for candidate in SiteIconLinks.candidates(html: html, pageURL: page) {
            guard let (data, response) = try? await session.data(from: candidate), data.count <= maximumBytes,
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false
            else { continue }
            if let png = await MainActor.run(body: { squarePNG(from: data) }) { return png }
        }
        return nil
    }

    /// The picture drawn into a square, or nil for data that is not a picture, or one so small
    /// that blown up to fill a tile it would blur: then the tile shows the name's first letter.
    @MainActor
    static func squarePNG(from data: Data) -> Data? {
        guard let image = NSImage(data: data) else { return nil }
        let pixels = image.representations.map { max($0.pixelsWide, $0.pixelsHigh) }.max() ?? 0
        // A drawing that scales, such as SVG, reports no pixels.
        guard pixels >= 32 || pixels == 0, image.size.width > 0, image.size.height > 0 else { return nil }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let scale = min(CGFloat(side) / image.size.width, CGFloat(side) / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(
            x: (CGFloat(side) - drawn.width) / 2, y: (CGFloat(side) - drawn.height) / 2,
            width: drawn.width, height: drawn.height))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
