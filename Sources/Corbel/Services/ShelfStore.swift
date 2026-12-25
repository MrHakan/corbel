import AppKit
import CorbelCore
import Observation
import UniformTypeIdentifiers
import Vision

/// Files parked in the island. Originals are referenced, never touched: everything Corbel makes itself
/// (dropped text, archives, smaller images) goes into its own folder.
@MainActor @Observable
final class ShelfStore {
    private(set) var items: [ShelfItem] = []
    var selection: Set<UUID> = []
    private(set) var busy: String?
    var message: String?

    let converter: ConvertService
    @ObservationIgnored var onConverted: ([URL]) -> Void = { _ in }

    @ObservationIgnored let folder: URL
    @ObservationIgnored private var index: URL { folder.deletingLastPathComponent().appendingPathComponent("shelf.json") }
    @ObservationIgnored private let persists: Bool

    init(root: URL? = nil, persists: Bool = true) {
        let base = root ?? URL.applicationSupportDirectory.appendingPathComponent("Corbel", isDirectory: true)
        folder = base.appendingPathComponent("Shelf", isDirectory: true)
        self.persists = persists
        converter = ConvertService(root: base, finds: persists)
        guard persists else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    /// The selection, or everything when nothing is selected.
    var targets: [ShelfItem] {
        let picked = items.filter { selection.contains($0.id) }
        return picked.isEmpty ? items : picked
    }

    // MARK: Contents

    func add(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where FileManager.default.fileExists(atPath: url.path) {
            items.removeAll { $0.url == url }
            items.insert(ShelfItem(url: url, bookmark: try? url.bookmarkData()), at: 0)
        }
        save()
    }

    func addText(_ text: String) {
        if case .link(let url)? = Clip.classify(text) { return addLink(url) }
        create(ShelfNames.fromText(text, ext: "txt"), Data(text.utf8))
    }

    func addLink(_ url: URL) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": url.absoluteString], format: .xml, options: 0) else { return }
        create(ShelfNames.fromText(url.host() ?? "Link", ext: "webloc"), data)
    }

    func addImage(_ png: Data) { create("Image.png", png) }

    private func create(_ name: String, _ data: Data) {
        let url = freeURL(name)
        do {
            try data.write(to: url)
            add([url])
        } catch {
            say("Couldn't save \(name)")
        }
    }

    func freeURL(_ name: String) -> URL {
        folder.appendingPathComponent(ShelfNames.unique(name) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) })
    }

    func remove(_ targets: [ShelfItem]) {
        let ids = Set(targets.map(\.id))
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        // Only files Corbel created go to the Trash; the user's own files stay where they are.
        for item in targets where item.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
            try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        }
        save()
    }

    func toggle(_ item: ShelfItem, extending: Bool) {
        if extending {
            if selection.remove(item.id) == nil { selection.insert(item.id) }
        } else {
            selection = selection == [item.id] ? [] : [item.id]
        }
    }

    // MARK: Actions

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            return say("AirDrop isn't available")
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    func copy(_ targets: [ShelfItem]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(targets.map { $0.url as NSURL })
        say(targets.count == 1 ? "Copied" : "Copied \(targets.count) files")
    }

    func reveal(_ targets: [ShelfItem]) { NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url)) }

    func zip(_ targets: [ShelfItem]) {
        guard !targets.isEmpty else { return }
        let name = targets.count == 1 ? (targets[0].name as NSString).deletingPathExtension + ".zip" : "Archive.zip"
        let output = freeURL(name), urls = targets.map(\.url)
        run("Zipping") { try FileWork.zip(urls, to: output); return [output] }
    }

    func shrink(_ targets: [ShelfItem]) {
        let jobs = targets.filter(\.isImage).map { item in
            (item.url, freeURL((item.name as NSString).deletingPathExtension + "-small.jpg"))
        }
        guard !jobs.isEmpty else { return say("No images selected") }
        run("Shrinking") { try jobs.map { try FileWork.shrink($0.0, to: $0.1); return $0.1 } }
    }

    /// `ownCopies` are files a browser or Photos wrote just for this; only the results are kept.
    func convert(_ urls: [URL], to target: String, ownCopies: Bool = false) {
        Task {
            defer { if ownCopies { urls.forEach { try? FileManager.default.removeItem(at: $0) } } }
            do {
                let results = try await converter.convert(urls, to: target, nextToOriginals: !ownCopies, fallback: folder)
                add(results)
                selection = Set(items.filter { results.map(\.standardizedFileURL).contains($0.url) }.map(\.id))
                onConverted(results)
            } catch let failure as ConvertService.Failure {
                say(failure.reason)
            } catch is CancellationError {
                say("Stopped")
            } catch {
                say("The conversion failed")
            }
        }
    }

    func copyText(from item: ShelfItem) {
        let url = item.url
        busy = "Reading"
        Task {
            let text = (try? await blocking { try FileWork.recognizeText(in: url) }) ?? ""
            busy = nil
            guard !text.isEmpty else { return say("No text found") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            say("Text copied")
        }
    }

    private func run(_ label: String, _ work: @escaping @Sendable () throws -> [URL]) {
        busy = label
        Task {
            let urls = try? await blocking(work)
            busy = nil
            if let urls { add(urls) } else { say("\(label) failed") }
        }
    }

    private func say(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in if self?.message == text { self?.message = nil } }
    }

    // MARK: Persistence

    private func save() {
        guard persists else { return }
        try? JSONEncoder().encode(items).write(to: index, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([ShelfItem].self, from: data) else { return }
        items = saved.compactMap { item in
            var item = item
            var stale = false
            if let bookmark = item.bookmark,
               let url = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, bookmarkDataIsStale: &stale) { item.url = url }
            return FileManager.default.fileExists(atPath: item.url.path) ? item : nil
        }
    }
}

extension ShelfItem {
    var isImage: Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false }
}

/// Runs work that waits for something (a program, a file, text recognition) on a dispatch queue. Swift has only as many
/// task threads as there are cores, and Vision needs a free one to finish: blocking them can lock up for good.
func blocking<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try work() }) }
    }
}

/// Plain file work, off the main thread.
enum FileWork {
    struct Failure: Error {}

    static func zip(_ urls: [URL], to output: URL) throws {
        let files = FileManager.default
        let staging = files.temporaryDirectory.appendingPathComponent("corbel-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        for url in urls {
            // APFS clones, so staging costs no space and equal names can be told apart.
            let name = ShelfNames.unique(url.lastPathComponent) { files.fileExists(atPath: staging.appendingPathComponent($0).path) }
            try files.copyItem(at: url, to: staging.appendingPathComponent(name))
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = ["-c", "-k", "--norsrc", staging.path, output.path]
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Failure() }
    }

    static func shrink(_ url: URL, to output: URL, maxPixel: Int = 2048, quality: Double = 0.72) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary),
              let target = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw Failure() }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure() }
    }

    static func recognizeText(in url: URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(url: url).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
