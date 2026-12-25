import AppKit
import CorbelCore
import Observation

/// macOS has no "clipboard changed" event, so this compares one integer a little more than once a second and
/// reads the contents only when it moved. History lives in memory and is gone when Corbel quits.
@MainActor @Observable
final class ClipboardService {
    private(set) var history = ClipHistory()
    /// macOS can ask, or refuse, when an app reads the clipboard on its own.
    private(set) var needsPermission = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let board: NSPasteboard
    @ObservationIgnored private var changeCount: Int

    private static let maxImageBytes = 12_000_000
    private static let maxTextLength = 200_000

    init(board: NSPasteboard = .general) {
        self.board = board
        changeCount = board.changeCount
    }

    func start() {
        guard timer == nil else { return }
        changeCount = board.changeCount
        checkPermission()
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        history = ClipHistory()
    }

    func checkPermission() {
        if #available(macOS 15.4, *) {
            needsPermission = [.ask, .alwaysDeny].contains(board.accessBehavior)
        }
    }

    func poll() {
        guard board.changeCount != changeCount else { return }
        changeCount = board.changeCount
        checkPermission()
        // Reading now would interrupt whatever the user is doing with a system prompt.
        guard !needsPermission else { return }
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard ClipHistory.shouldRecord(types: board.types?.map(\.rawValue) ?? [], sourceBundleID: source),
              let content = Self.read(board) else { return }
        history.record(Clip(content: content, sourceBundleID: source))
    }

    private static func read(_ board: NSPasteboard) -> Clip.Content? {
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            return .files(files)
        }
        if let text = board.string(forType: .string), text.count <= maxTextLength, let content = Clip.classify(text) { return content }
        if let png = board.data(forType: .png), png.count <= maxImageBytes { return .image(png) }
        if let tiff = board.data(forType: .tiff), tiff.count <= maxImageBytes * 4,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]), png.count <= maxImageBytes {
            return .image(png)
        }
        return nil
    }

    func copy(_ clip: Clip) {
        board.clearContents()
        switch clip.content {
        case .text(let text): board.setString(text, forType: .string)
        case .link(let url): board.setString(url.absoluteString, forType: .string)
        case .color(let hex): board.setString(hex, forType: .string)
        case .image(let png): board.setData(png, forType: .png)
        case .files(let urls): board.writeObjects(urls as [NSURL])
        }
        changeCount = board.changeCount
        var fresh = clip
        fresh.date = Date()
        history.record(fresh)
    }

    func togglePin(_ clip: Clip) { history.togglePin(clip.id) }
    func remove(_ clip: Clip) { history.remove(clip.id) }
    func clear() { history.clearUnpinned() }

    func preview(_ clips: [Clip]) { clips.reversed().forEach { history.record($0) } }
}
