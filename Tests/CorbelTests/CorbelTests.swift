import AppKit
import CorbelCore
import Foundation
import SwiftUI
import Testing
@testable import Corbel

private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("corbel-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func png(_ size: Int, text: String = "") -> Data {
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        NSColor.white.setFill()
        rect.fill()
        (text as NSString).draw(at: NSPoint(x: 40, y: size / 2), withAttributes: [.font: NSFont.systemFont(ofSize: 90), .foregroundColor: NSColor.black])
        return true
    }
    return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
}

@Suite struct FileWorkTests {
    @Test func zipKeepsFilesWithTheSameName() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        var urls: [URL] = []
        for name in ["one", "two"] {
            let folder = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            urls.append(folder.appendingPathComponent("a.txt"))
            try Data(name.utf8).write(to: urls.last!)
        }
        let zip = dir.appendingPathComponent("out.zip"), out = dir.appendingPathComponent("out")
        try FileWork.zip(urls, to: zip)
        let task = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, out.path])
        task.waitUntilExit()
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted() == ["a 2.txt", "a.txt"])
        #expect(FileManager.default.fileExists(atPath: urls[0].path))
    }

    @Test func shrinkCapsTheLongEdge() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("in.png"), output = dir.appendingPathComponent("out.jpg")
        try png(1500).write(to: input)
        try FileWork.shrink(input, to: output, maxPixel: 600)
        let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
        #expect(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width == 600)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil, "needs the on-device text model"))
    func readsTextFromImages() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("text.png")
        try png(900, text: "Hello island").write(to: input)
        #expect(try await blocking { try FileWork.recognizeText(in: input) }.contains("Hello island"))
    }
}

@MainActor @Suite struct StoreTests {
    @Test func shelfFollowsRenamesAndLeavesOriginalsAlone() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("draft.txt"), renamed = dir.appendingPathComponent("final.txt")
        try Data("x".utf8).write(to: file)
        let shelf = ShelfStore(root: dir.appendingPathComponent("support"))
        shelf.add([file, file])
        #expect(shelf.items.count == 1)
        try FileManager.default.moveItem(at: file, to: renamed)

        let reopened = ShelfStore(root: dir.appendingPathComponent("support"))
        #expect(reopened.items.first?.name == "final.txt")
        reopened.remove(reopened.items)
        #expect(reopened.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: renamed.path))
    }

    @Test func droppedTextBecomesAFile() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = ShelfStore(root: dir)
        shelf.addText("Shopping: milk")
        shelf.addText("https://example.com/page")
        #expect(shelf.items.map(\.name) == ["example.com.webloc", "Shopping- milk.txt"])
    }

    @Test func clipboardRecordsCopiesButNotSecrets() {
        let board = NSPasteboard(name: .init("corbel-tests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let service = ClipboardService(board: board)
        board.clearContents()
        board.setString("first", forType: .string)
        service.poll()
        board.clearContents()
        board.setString("hunter2", forType: .string)
        board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        service.poll()
        board.clearContents()
        board.setString("https://example.com", forType: .string)
        service.poll()
        #expect(service.history.clips.map(\.searchText) == ["https://example.com", "first"])

        service.copy(service.history.clips[1])
        service.poll()
        #expect(board.string(forType: .string) == "first")
        #expect(service.history.clips.map(\.searchText) == ["first", "https://example.com"])
    }

    @Test func settingsSurviveARestart() {
        let name = "corbel-tests-\(UUID().uuidString)", store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let prefs = Prefs(store: store)
        #expect(prefs.openGesture == .hover && !prefs.calendar && !prefs.weather)
        prefs.openGesture = .click
        prefs.place = Place(id: 1, name: "Lisbon", latitude: 38.7, longitude: -9.1)
        #expect(Prefs(store: store).openGesture == .click)
        #expect(Prefs(store: store).place?.name == "Lisbon")
    }
}

/// Stands in for Filee: knows two formats, and "converts" by copying.
private let fakeFilee = """
#!/bin/bash
if [ "$1" = formats ]; then
  case "$2" in
    heic) echo '{"id":"heic","category":"image","targets":["jpg","png"]}' ;;
    jpg) echo '{"id":"jpg","category":"image","targets":["png"]}' ;;
    *) echo '{"error":"unknown format"}'; exit 2 ;;
  esac
  exit
fi
shift; inputs=(); while [ "$1" != --to ]; do inputs+=("$1"); shift; done
to="$2"; out="$4"; list=""
for f in "${inputs[@]}"; do
  name="$(basename "$f")"; made="$out/${name%.*}.$to"
  echo "{\\"event\\":\\"progress\\",\\"source\\":\\"$f\\",\\"fraction\\":1}" >&2
  if grep -q broken "$f"; then list="$list,{\\"source\\":\\"$f\\",\\"state\\":\\"failed\\",\\"outputs\\":[],\\"error\\":\\"no\\"}"
  else cp "$f" "$made"; list="$list,{\\"source\\":\\"$f\\",\\"state\\":\\"done\\",\\"outputs\\":[\\"$made\\"]}"; fi
done
echo "{\\"files\\":[${list:1}]}"
"""

@MainActor @Suite struct ConvertTests {
    private func service(in dir: URL) async throws -> ConvertService {
        let cli = dir.appendingPathComponent("filee-cli")
        try Data(fakeFilee.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let service = ConvertService(root: dir, finds: false)
        service.use(cli)
        await service.learn(["HEIC", "jpg", "zzz", ""])
        return service
    }

    @Test func offersFormatsOnlyWhenEveryFileFits() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = try await service(in: dir)
        #expect(service.suggestions(for: ["heic"]) == ["jpg", "png"])
        #expect(service.suggestions(for: ["heic", "jpg"]) == ["png", "jpg"] || service.suggestions(for: ["heic", "jpg"]) == ["jpg", "png"])
        #expect(service.suggestions(for: ["heic", "zzz"]).isEmpty)
        #expect(service.suggestions(for: [""]).isEmpty)
    }

    @Test func resultsGoNextToTheOriginalsAndReplaceNothing() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = try await service(in: dir), files = FileManager.default
        let one = dir.appendingPathComponent("one"), two = dir.appendingPathComponent("two"), spare = dir.appendingPathComponent("spare")
        for folder in [one, two] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(folder.lastPathComponent.utf8).write(to: folder.appendingPathComponent("a b.heic"))
        }
        try Data("mine".utf8).write(to: one.appendingPathComponent("a b.jpg"))
        let sources = [one, two].map { $0.appendingPathComponent("a b.heic") } + [one.appendingPathComponent("a b.jpg")]
        let results = try await service.convert(sources, to: "jpg", nextToOriginals: true, fallback: spare)
        #expect(results.count == 2)
        #expect(try String(contentsOf: one.appendingPathComponent("a b.jpg"), encoding: .utf8) == "mine")
        #expect(try String(contentsOf: one.appendingPathComponent("a b 2.jpg"), encoding: .utf8) == "one")
        #expect(try files.contentsOfDirectory(atPath: two.path).count == 2)
        #expect(sources.allSatisfy { files.fileExists(atPath: $0.path) })
        #expect(service.progress == nil)
    }

    @Test func fallsBackToTheShelfFolderWhenTheOriginalsFolderIsReadOnly() async throws {
        let dir = try scratch(), files = FileManager.default
        let locked = dir.appendingPathComponent("locked"), spare = dir.appendingPathComponent("spare")
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path); try? files.removeItem(at: dir) }
        let service = try await service(in: dir)
        try files.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locked.appendingPathComponent("a.heic"))
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        let results = try await service.convert([locked.appendingPathComponent("a.heic")], to: "png", nextToOriginals: true, fallback: spare)
        #expect(results.map(\.path) == [spare.appendingPathComponent("a.png").path])
    }

    @Test func reportsFailuresAndKeepsGoing() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = try await service(in: dir)
        let bad = dir.appendingPathComponent("bad.heic"), good = dir.appendingPathComponent("good.heic")
        try Data("broken".utf8).write(to: bad)
        try Data("fine".utf8).write(to: good)
        await #expect(throws: ConvertService.Failure.self) { try await service.convert([bad], to: "jpg", nextToOriginals: true, fallback: dir) }
        #expect(try await service.convert([bad, good], to: "jpg", nextToOriginals: true, fallback: dir).map(\.lastPathComponent) == ["good.jpg"])
    }

    @Test func refusesADownloadThatWasTamperedWith() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = dir.appendingPathComponent("x.tar.gz")
        try Data("not filee".utf8).write(to: archive)
        #expect(throws: ConvertService.Failure.self) { try ConvertService.unpack(archive, into: dir.appendingPathComponent("Filee")) }
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("Filee").path))
    }

    /// Downloads the real Filee and converts with it: CORBEL_LIVE=<folder> swift test --filter realFilee
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CORBEL_LIVE"] != nil, "downloads 140 MB"))
    func realFilee() async throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CORBEL_LIVE"]!, isDirectory: true), dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = ConvertService(root: root)
        if service.cli == nil { await service.install() }
        #expect(service.cli != nil, "\(service.engine)")
        let input = dir.appendingPathComponent("Grüße aus İzmir.png")
        try png(400).write(to: input)
        await service.learn(["png"])
        #expect(service.suggestions(for: ["png"]).first == "jpg")
        let results = try await service.convert([input], to: "jpg", nextToOriginals: true, fallback: dir)
        #expect(results.map(\.lastPathComponent) == ["Grüße aus İzmir.jpg"])
        #expect(CGImageSourceCreateWithURL(results[0] as CFURL, nil).flatMap(CGImageSourceGetType) as String? == "public.jpeg")
    }
}

/// A drag at a fixed place in the window, as AppKit would report it.
private final class FakeDrag: NSObject, NSDraggingInfo {
    var draggingLocation: NSPoint
    init(at point: NSPoint) { draggingLocation = point }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation = NSDraggingFormation.none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

@MainActor private final class DropRecorder: IslandHostDelegate {
    var point = CGPoint.zero
    func pointerEntered() {}
    func pointerExited() {}
    func pointerMoved() {}
    func swiped(down: Bool) {}
    func dragEntered(_ board: NSPasteboard) {}
    func dragMoved(to point: CGPoint) { self.point = point }
    func dragEnded() {}
    func dropped(_ info: NSDraggingInfo, at point: CGPoint) -> Bool { self.point = point; return true }
}

@MainActor @Suite struct DropZoneTests {
    /// Lights up each target, finds the lit pixels in the drawn window and drops exactly there.
    @Test func aDropLandsOnTheTargetUnderThePointer() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = ShelfStore(root: dir, persists: false)
        shelf.converter.preview(formats: ["heic": FileFormat(id: "heic", category: "image", targets: ["png", "jpg", "webp", "tiff", "gif", "ico", "avif", "pdf"])])
        let model = AppModel(prefs: Prefs(store: UserDefaults(suiteName: "corbel.tests.\(UUID().uuidString)")!), shelf: shelf)
        let presenter = IslandPresenter(model: model, metrics: NotchMetrics(width: 186, height: 32, hasNotch: true))
        (presenter.isExpanded, presenter.tab, presenter.isDropTargeted, presenter.dragExtensions) = (true, .shelf, true, ["heic"])
        let host = IslandHostView(content: IslandView(model: model, presenter: presenter)), recorder = DropRecorder()
        host.delegate = recorder
        // Smaller than the canvas, like the real panel around the open island.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 704, height: 260), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host

        #expect(presenter.dragFormats.count == 8)
        for zone in [DropZone.airDrop, .shelf] + presenter.dragFormats.map(DropZone.format) {
            presenter.dropZone = zone
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            let lit = try #require(litCenter(of: host), "\(zone) isn't drawn")
            #expect(host.performDragOperation(FakeDrag(at: lit)))
            #expect(presenter.zone(at: recorder.point) == zone, "\(zone) lit at \(lit)")
            _ = host.draggingUpdated(FakeDrag(at: lit))
            #expect(presenter.zone(at: recorder.point) == zone)
        }
    }

    /// Center of the white tile, in window coordinates (origin bottom left).
    private func litCenter(of view: NSView) -> CGPoint? {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        var box = CGRect.null
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            var run = 0
            for x in 0..<bitmap.pixelsWide {
                let color = bitmap.colorAt(x: x, y: y)
                run = color.map { $0.alphaComponent > 0.95 && $0.redComponent > 0.95 && $0.greenComponent > 0.95 } == true ? run + 1 : 0
                // Longer than any stroke of a letter or icon.
                if CGFloat(run) > 30 * scale { box = box.union(CGRect(x: x - run, y: y, width: run, height: 1)) }
            }
        }
        return box.isNull ? nil : CGPoint(x: box.midX / scale, y: view.bounds.height - box.midY / scale)
    }
}

@MainActor @Suite struct IslandTests {
    private func model() throws -> (AppModel, URL) {
        let dir = try scratch()
        return (AppModel(prefs: Prefs(store: UserDefaults(suiteName: "corbel.tests.\(UUID().uuidString)")!), shelf: ShelfStore(root: dir, persists: false)), dir)
    }

    private func brightPixels(_ view: some View, in area: CGRect) -> Int {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 760, height: 120)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        var count = 0
        for y in Int(area.minY * scale)..<Int(area.maxY * scale) {
            for x in Int(area.minX * scale)..<Int(area.maxX * scale) where (bitmap.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.8 { count += 1 }
        }
        return count
    }

    /// The open island is built before it is shown. That must not push what the closed one shows out of sight.
    @Test func closedContentStaysWhileTheOpenIslandWaits() throws {
        let (model, dir) = try model()
        defer { try? FileManager.default.removeItem(at: dir) }
        model.show(.level(Level(kind: .volume, value: 0.6)), for: 60)
        for prepared in [false, true] {
            let presenter = IslandPresenter(model: model, metrics: NotchMetrics(width: 186, height: 32, hasNotch: true))
            presenter.isPrepared = prepared
            let island = IslandView(model: model, presenter: presenter).frame(width: 760, height: 120)
            #expect(brightPixels(island, in: CGRect(x: 473, y: 8, width: 100, height: 16)) > 150, "level bar, prepared: \(prepared)")
        }
    }

    /// Displays come and go and the settings open and close: nothing of them may stay behind.
    @Test func closedIslandsAndSettingsLeaveMemory() throws {
        weak var island: IslandController?, panel: NSWindow?, settings: NSView?, model: AppModel?
        try autoreleasepool {
            let (made, dir) = try self.model()
            defer { try? FileManager.default.removeItem(at: dir) }
            made.prefs.haptics = false
            model = made
            if let screen = NSScreen.screens.first {
                let before = NSApplication.shared.windows
                let controller = IslandController(screen: screen, model: made)
                island = controller
                panel = NSApplication.shared.windows.first { window in window is IslandPanel && !before.contains { $0 === window } }
                #expect(panel != nil)
                panel?.alphaValue = 0.01
                panel?.ignoresMouseEvents = true
                controller.expand(.tools)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                controller.tearDown()
            }
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let view = NSHostingView(rootView: SettingsView(model: made))
            settings = view
            window.contentView = view
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            window.contentView = nil
            window.close()
        }
        // Delayed work, like the island being taken apart after closing, may hold on for a moment.
        let deadline = Date().addingTimeInterval(5)
        while island != nil || panel != nil || settings != nil || model != nil, Date() < deadline {
            autoreleasepool { _ = RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        }
        #expect(island == nil && panel == nil, "island")
        #expect(settings == nil, "settings")
        #expect(model == nil, "model")
    }

    /// One black shape that grows and shrinks. If SwiftUI took the open island for a new view it would fade one in and the
    /// other out instead, and what is behind the island would shine through both.
    @Test(arguments: [Surface.black, .smoke]) func theIslandNeverTurnsTransparentWhileItMoves(surface: Surface) throws {
        let (model, dir) = try model()
        defer { try? FileManager.default.removeItem(at: dir) }
        model.prefs.surface = surface
        let presenter = IslandPresenter(model: model, metrics: NotchMetrics(width: 186, height: 32, hasNotch: true))
        presenter.isPrepared = true
        let host = NSHostingView(rootView: IslandView(model: model, presenter: presenter).frame(width: 760, height: 320).background(.white))
        host.frame = CGRect(x: 0, y: 0, width: 760, height: 320)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        for open in [true, false] {
            presenter.isExpanded = open
            for _ in 0..<12 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.025))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                // Beside the center line, high enough to be inside the closed island as well.
                let color = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2 + 20, y: bitmap.pixelsHigh * 3 / 320))
                #expect(color.brightnessComponent < 0.06, "\(surface), \(open ? "opening" : "closing")")
            }
        }
    }

    /// The whole card reacts, not just the small switch or symbol on it.
    @Test func aCardIsPressedAnywhere() throws {
        for point in [CGPoint(x: 14, y: 30), CGPoint(x: 112, y: 8), CGPoint(x: 205, y: 50)] {
            var rows = 0, cards = 0
            let row = GlanceRow(title: "Keep awake", action: { rows += 1 }) { Text("Off") } icon: { Image(systemName: "cup.and.saucer") } trailing: { Image(systemName: "power") }
            let card = Card(action: { cards += 1 }) { Text("Off") }
            try click(row.frame(width: 224, height: 60), at: point)
            try click(card.frame(width: 224, height: 60), at: point)
            #expect(rows == 1, "row at \(point)")
            #expect(cards == 1, "card at \(point)")
        }
    }

    /// The switch on a card is a button inside a button. One press must not count twice.
    @Test func theSmallSwitchOnACardCountsOnce() throws {
        var presses = 0
        let card = Card(action: { presses += 1 }) {
            HStack { Text("Keep awake"); Spacer(); Switch(isOn: false, tint: .white, label: "Keep awake") { presses += 1 } }
        }
        try click(card.frame(width: 224, height: 60), at: CGPoint(x: 196, y: 38))
        #expect(presses == 1)
    }

    @Test func pickingAClipCopiesItAndKeepsItsPlaceWhileItAnswers() throws {
        let (model, dir) = try model()
        defer { try? FileManager.default.removeItem(at: dir) }
        let board = NSPasteboard.withUniqueName(), clipboard = ClipboardService(board: board)
        defer { board.releaseGlobally() }
        clipboard.preview([Clip(content: .text("first")), Clip(content: .text("second"))])
        let presenter = IslandPresenter(model: model, metrics: NotchMetrics(width: 186, height: 32, hasNotch: true))
        // Second card, below its text.
        try click(ClipboardTab(clipboard: clipboard, presenter: presenter).frame(width: 600, height: 150), at: CGPoint(x: 210, y: 40), size: CGSize(width: 600, height: 150))
        #expect(board.string(forType: .string) == "second")
        #expect(clipboard.history.clips.first?.content == .text("second"))
    }

    /// A new tracking area reports a pointer that is already there once more. Every report used to tap the trackpad.
    @Test func thePointerEntersOnceUntilItLeaves() throws {
        let delegate = PointerLog(), host = IslandHostView(content: Color.clear)
        host.delegate = delegate
        host.setFrameSize(CGSize(width: 300, height: 60))
        host.islandSize = CGSize(width: 200, height: 40)
        #expect(host.islandRect == CGRect(x: 50, y: 20, width: 200, height: 40))
        // The window grows before the island does; the island has to stay at its top center.
        host.setFrameSize(CGSize(width: 700, height: 250))
        #expect(host.islandRect == CGRect(x: 250, y: 210, width: 200, height: 40))
        let event = { (type: NSEvent.EventType, y: CGFloat) in
            try #require(NSEvent.enterExitEvent(with: type, location: CGPoint(x: 300, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        }
        // Two points below the island: AppKit says it entered, but it didn't.
        host.mouseEntered(with: try event(.mouseEntered, 208))
        #expect(delegate.log.isEmpty)
        for _ in 0..<3 { host.mouseEntered(with: try event(.mouseEntered, 230)) }
        #expect(delegate.log == ["in"])
        for _ in 0..<2 { host.mouseExited(with: try event(.mouseExited, 100)) }
        // Pushed against the edge of the screen.
        host.mouseEntered(with: try event(.mouseEntered, 250))
        #expect(delegate.log == ["in", "out", "in"])
    }

    /// Straight to the window: waiting on the app's event queue in here ends the whole test process, with exit code 0.
    private func click(_ view: some View, at point: CGPoint, size: CGSize = CGSize(width: 224, height: 60)) throws {
        let window = IslandPanel()
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                                                             pressure: type == .leftMouseDown ? 1 : 0)))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
    }
}

/// Reads this Mac's battery and moves its charge limit for a moment: CORBEL_LIVE_BATTERY=1 swift test --filter BatteryLive
@MainActor @Suite struct BatteryLiveTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CORBEL_LIVE_BATTERY"] != nil)) func realBattery() async throws {
        let care = BatteryCare()
        care.readTemperature()
        await care.loadDetails()
        let temperature = try #require(care.temperature), health = try #require(care.health), limit = try #require(care.chargeLimit)
        print("battery \(temperature)° health \(health)% cycles \(care.cycles ?? -1) limit \(limit) of \(care.chargeLimits)")
        #expect((5..<70).contains(temperature))
        let other = try #require(care.chargeLimits.first { $0 != limit })
        for target in [other, limit] {
            care.setChargeLimit(target)
            try await Task.sleep(for: .seconds(2))
            await care.loadDetails()
            #expect(care.chargeLimit == target)
        }
    }
}

@MainActor @Suite struct HeatPauseTests {
    private final class Pauser: ChargePausing {
        var log: [String] = [], answer: (held: Int, limit: Int)? = (60, 80), onLost: @MainActor () -> Void = {}
        func hold(onLost: @escaping @MainActor () -> Void) async -> (held: Int, limit: Int)? {
            log.append("hold")
            self.onLost = onLost
            return answer
        }
        func letGo() { log.append("go") }
    }

    private let charging = PowerService.State(percent: 60, isPluggedIn: true, isCharging: true)

    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    @Test func pausesWhileHotAndOnlyThen() async {
        let pauser = Pauser()
        var degrees = 36.0, told = 0
        let care = BatteryCare(pauser: pauser, reading: { degrees })
        care.onPause = { _ in told += 1 }
        care.powerChanged(charging)
        await settle()
        #expect(!care.isPaused && pauser.log.isEmpty, "off by default")
        care.start(limit: 35)
        await settle()
        care.powerChanged(.init(percent: 60, isPluggedIn: true, isCharging: false))
        await settle()
        #expect(care.isPaused && told == 1 && pauser.log == ["hold"])
        degrees = 32
        care.powerChanged(.init(percent: 60, isPluggedIn: true, isCharging: false))
        #expect(!care.isPaused && pauser.log == ["hold", "go"])
        degrees = 36
        care.powerChanged(charging)
        await settle()
        #expect(care.isPaused)
        care.powerChanged(.init(percent: 60, isPluggedIn: false, isCharging: false))
        #expect(!care.isPaused && pauser.log == ["hold", "go", "hold", "go"])
        care.powerChanged(charging)
        await settle()
        care.stop()
        #expect(!care.isPaused && pauser.log.last == "go")
    }

    @Test func saysSoWhenItCannotPause() async {
        let pauser = Pauser()
        pauser.answer = nil
        let care = BatteryCare(pauser: pauser, reading: { 40 })
        care.start(limit: 35)
        care.powerChanged(charging)
        await settle()
        #expect(!care.isPaused && care.isIgnored)
        pauser.answer = (60, 80)
        care.powerChanged(charging)
        await settle()
        #expect(care.isPaused && !care.isIgnored)
        // The helper went away: ask again. The timer may have asked before that as well, if the other suites took long enough.
        let asked = pauser.log.filter { $0 == "hold" }.count
        pauser.onLost()
        await settle()
        #expect(care.isPaused && pauser.log.filter { $0 == "hold" }.count == asked + 1)
        care.stop()
    }
}

@MainActor private final class PointerLog: IslandHostDelegate {
    var log: [String] = []
    func pointerEntered() { log.append("in") }
    func pointerExited() { log.append("out") }
    func pointerMoved() {}
    func swiped(down: Bool) {}
    func dragEntered(_ board: NSPasteboard) {}
    func dragMoved(to point: CGPoint) {}
    func dragEnded() {}
    func dropped(_ info: NSDraggingInfo, at point: CGPoint) -> Bool { false }
}

@MainActor @Suite struct KeepAwakeTests {
    private final class Lid: LidGuarding {
        var angle: Int?
        func hold(angle: Int) { self.angle = angle }
        func release() { angle = nil }
    }

    @Test func nonStopAloneTurnsItOnAndOffAgain() {
        let lid = Lid(), awake = KeepAwake(lid: lid, hasLid: true)
        defer { awake.quit() }
        awake.apply(.init(nonStop: true, angle: 60))
        #expect(awake.isOn && awake.holdsLid && lid.angle == 60)
        awake.apply(.init(nonStop: true, angle: 30))
        #expect(lid.angle == 30)
        awake.apply(.init(nonStop: false, angle: 30))
        #expect(!awake.isOn && !awake.holdsLid && lid.angle == nil)
    }

    @Test func whatWasOnBeforeStaysOn() {
        let lid = Lid(), awake = KeepAwake(lid: lid, hasLid: true)
        defer { awake.quit() }
        awake.start()
        #expect(lid.angle == nil)
        awake.apply(.init(nonStop: true))
        awake.apply(.init(nonStop: false))
        #expect(awake.isOn && lid.angle == nil)
    }

    @Test func turningItOffEndsNonStopToo() {
        let lid = Lid(), awake = KeepAwake(lid: lid, hasLid: true)
        defer { awake.quit() }
        var ended = 0
        awake.onEnd = { ended += 1 }
        awake.apply(.init(nonStop: true))
        awake.stop()
        #expect(ended == 1 && lid.angle == nil)
    }

    @Test func almostEmptyBatteryGivesTheLidBack() {
        let lid = Lid(), awake = KeepAwake(lid: lid, hasLid: true)
        defer { awake.quit() }
        awake.apply(.init(nonStop: true))
        awake.powerChanged(PowerService.State(percent: 9, isPluggedIn: false, isCharging: false))
        #expect(lid.angle == nil && awake.isOn)
        awake.powerChanged(PowerService.State(percent: 9, isPluggedIn: true, isCharging: true))
        #expect(lid.angle == 45)
    }

    @Test func followsAgentsThatWriteTheirSessionDown() async throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let sessions = home.appendingPathComponent(".codex/sessions/2026")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let lid = Lid(), awake = KeepAwake(lid: lid, watch: AgentWatch(home: home), hasLid: true)
        defer { awake.quit() }
        awake.apply(.init(followsAgents: true, nonStop: true))
        #expect(!awake.isAwake && lid.angle == nil)
        for turn in 0..<100 where awake.agents.isEmpty {
            try Data("\(turn)".utf8).write(to: sessions.appendingPathComponent("rollout.jsonl"))
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(awake.agents == [.codex] && lid.angle == 45 && !awake.isOn)
        awake.apply(.init(followsAgents: false, nonStop: false))
        #expect(!awake.isAwake && lid.angle == nil)
    }
}
