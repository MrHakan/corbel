import AppKit
import CorbelCore
import Foundation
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
    func readsTextFromImages() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("text.png")
        try png(900, text: "Hello island").write(to: input)
        #expect(try FileWork.recognizeText(in: input).contains("Hello island"))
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
