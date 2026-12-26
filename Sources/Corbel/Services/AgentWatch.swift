import CorbelCore
import CoreServices
import Foundation

/// Notices when a coding agent is at work on this Mac. It looks at when files change, never at what is in a conversation.
@MainActor
final class AgentWatch {
    var onChange: ([Agent]) -> Void = { _ in }
    private var working: [Agent] = [] { didSet { if working != oldValue { onChange(working) } } }
    private var activity = AgentActivity()
    private var stream: FSEventStreamRef?
    private var timer: Timer?
    private var folders: [(agent: Agent, path: String)] = []
    private let home: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    func start() {
        guard timer == nil else { return }
        // Events carry the real path, also where the folder is a link.
        let base = Self.realPath(home.path) ?? home.path
        folders = Agent.allCases.compactMap { agent in
            agent.folder.map { (agent, Self.realPath(home.appendingPathComponent($0).path) ?? base + "/" + $0) }
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
            guard let info else { return }
            let me = Unmanaged<AgentWatch>.fromOpaque(info).takeUnretainedValue()
            let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            MainActor.assumeIsolated { me.changed(paths) }
        }, &context, folders.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 3,
           FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        activity = AgentActivity()
        working = []
    }

    private func changed(_ paths: [String]) {
        for (agent, folder) in folders where paths.contains(where: { $0.hasPrefix(folder) }) { activity.wrote(agent, at: Date()) }
        check()
    }

    private func check() { working = activity.working(at: Date(), hermes: isHermesWorking()) }

    /// One gateway usually serves every profile, but a profile can have its own.
    private func isHermesWorking() -> Bool {
        let root = home.appendingPathComponent(".hermes"), profiles = root.appendingPathComponent("profiles")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: profiles.path)) ?? []
        return ([root] + names.map(profiles.appendingPathComponent)).contains { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("gateway_state.json")) else { return false }
            return HermesGateway.isWorking(data, now: Date()) { kill($0, 0) == 0 }
        }
    }

    private static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }
}
