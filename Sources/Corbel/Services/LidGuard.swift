import CorbelCore
import Foundation

@MainActor
protocol LidGuarding: AnyObject {
    /// Keeps the Mac on with the lid closed, and the screen dark below this angle.
    func hold(angle: Int)
    func release()
}

/// Runs `CorbelLid`, which does the work and cleans up even when Corbel crashes.
@MainActor
final class LidGuard: LidGuarding {
    /// The angle asked for, nil when the lid is macOS's business again.
    private var wanted: Int?
    private var process: Process?
    private var input: FileHandle?
    private let store: UserDefaults
    private static let mark = "lidHeld"

    init(store: UserDefaults = .standard) {
        self.store = store
        // Only when both were killed at once: nobody was left to put it back.
        if store.bool(forKey: Self.mark) { putBack() }
    }

    static var tool: URL {
        let folder = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).deletingLastPathComponent()
        let bundled = folder.deletingLastPathComponent().appendingPathComponent("Helpers/CorbelLid")
        return FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : folder.appendingPathComponent("CorbelLid")
    }

    func hold(angle: Int) {
        guard angle != wanted else { return }
        wanted = angle
        if let input { try? input.write(contentsOf: Data("\(angle)\n".utf8)) } else { launch(angle) }
    }

    func release() {
        wanted = nil
        try? input?.close()
        (process, input) = (nil, nil)
        store.set(false, forKey: Self.mark)
    }

    private func launch(_ angle: Int) {
        let process = Process(), pipe = Pipe()
        process.executableURL = Self.tool
        process.arguments = ["\(angle)"]
        process.standardInput = pipe
        process.terminationHandler = { [weak self] process in Task { @MainActor in self?.ended(process) } }
        // Writing to a helper that is gone must not end Corbel.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? process.run()) != nil else { return }
        (self.process, input) = (process, pipe.fileHandleForWriting)
        store.set(true, forKey: Self.mark)
    }

    /// It never ends by itself while it is wanted, so somebody killed it.
    private func ended(_ process: Process) {
        guard process === self.process else { return }
        (self.process, input) = (nil, nil)
        putBack()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if let self, let wanted, self.process == nil { launch(wanted) }
        }
    }

    private func putBack() { if !Clamshell.hasExternalDisplay { Clamshell.setSleeps(true) } }
}
