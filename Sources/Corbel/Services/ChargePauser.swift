import CorbelCore
import Foundation

/// Stops and restarts charging. The real one is Corbel's helper; tests bring their own.
@MainActor
protocol ChargePausing: AnyObject {
    /// Where charging stays and the limit from before, nil if it didn't work. `onLost` is called when a pause ends by itself.
    func hold(onLost: @escaping @MainActor () -> Void) async -> (held: Int, limit: Int)?
    func letGo()
}

@MainActor
final class ChargePauser: ChargePausing {
    private var connection: NSXPCConnection?

    private static let bundledTool = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/CorbelCharge").path
    private static let bundledJob = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchDaemons/\(ChargeHelper.id).plist").path

    /// Limits below 80% came with macOS 27.
    static var isSupported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 && FileManager.default.fileExists(atPath: bundledJob)
    }

    /// The one that belongs to this version.
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: ChargeHelper.tool) && FileManager.default.contentsEqual(atPath: bundledJob, andPath: ChargeHelper.job)
    }

    func hold(onLost: @escaping @MainActor () -> Void) async -> (held: Int, limit: Int)? {
        letGo()
        let connection = Self.connect(), id = ObjectIdentifier(connection)
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                guard let self, let current = self.connection, ObjectIdentifier(current) == id else { return }
                self.letGo()
                onLost()
            }
        }
        connection.interruptionHandler = lost
        connection.invalidationHandler = lost
        self.connection = connection
        let result = await Self.ask(connection) { helper, reply in helper.hold { reply($0 > 0 ? ($0, $1) : nil) } }
        if result == nil, self.connection === connection { letGo() }
        return result
    }

    /// The helper notices and puts the old limit back.
    func letGo() {
        let old = connection
        connection = nil
        old?.invalidate()
    }

    /// Asks for an administrator password. False if it was refused or didn't work.
    static func install() async -> Bool {
        let quoted = { (path: String) in "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        launchctl bootout system/\(ChargeHelper.id) 2>/dev/null
        /usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools &&
        /usr/bin/install -o root -g wheel -m 755 \(quoted(bundledTool)) \(ChargeHelper.tool) &&
        /usr/bin/xattr -c \(ChargeHelper.tool) &&
        /usr/bin/install -o root -g wheel -m 644 \(quoted(bundledJob)) \(ChargeHelper.job) &&
        for try in 1 2 3 4 5 6 7 8; do launchctl bootstrap system \(ChargeHelper.job) && exit 0; sleep 1; done
        rm -f \(ChargeHelper.job) \(ChargeHelper.tool)
        exit 1
        """
        let done = try? await blocking {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "on run argv", "-e", "do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges",
                                 "-e", "end run", script, "Corbel installs a small helper that can pause charging."]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
        return done == true && isInstalled
    }

    /// No password this time, the helper removes itself.
    static func uninstall() async -> Bool {
        let connection = connect()
        defer { connection.invalidate() }
        return await ask(connection) { helper, reply in helper.uninstall { reply($0) } } ?? false
    }

    private static func connect() -> NSXPCConnection {
        // A system service, unless it was started for a test by the user.
        let isTest = ProcessInfo.processInfo.environment["CORBEL_USER_HELPER"] != nil
        let connection = NSXPCConnection(machServiceName: ChargeHelper.id, options: isTest ? [] : .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: ChargeHelperProtocol.self)
        connection.resume()
        return connection
    }

    /// XPC calls either the reply or the error handler. Without an answer the connection is closed, which is an error too.
    private static func ask<T: Sendable>(_ connection: NSXPCConnection,
                                         _ question: (ChargeHelperProtocol, @escaping @Sendable (T?) -> Void) -> Void) async -> T? {
        let timeout = Task {
            try await Task.sleep(for: .seconds(25))
            connection.invalidate()
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { done in
            let helper = connection.remoteObjectProxyWithErrorHandler { _ in done.resume(returning: nil) } as? ChargeHelperProtocol
            guard let helper else { return done.resume(returning: nil) }
            question(helper) { done.resume(returning: $0) }
        }
    }
}
