import CorbelCore
import CryptoKit
import Foundation
import Observation

/// Converts files with Filee (https://github.com/KnifeLemon/Filee, MIT), a separate program Corbel runs on this Mac.
/// An installed Filee is used as it is; otherwise Corbel can fetch its own copy on request.
@MainActor @Observable
final class ConvertService {
    enum Engine: Equatable {
        case missing
        case installing(Double?)
        case ready(URL)
        case failed(String)
    }

    struct Failure: Error { var reason: String }

    /// The release Corbel is tested with. The checksums are the ones GitHub and Filee publish for it.
    nonisolated static let version = "2.8.0"
    #if arch(arm64)
    nonisolated private static let build = (name: "osx-arm64", sha256: "f69aab1e14b655942650cc63baf0d809bf352e7f3751450140c80209ede62d81")
    #else
    nonisolated private static let build = (name: "osx-x64", sha256: "5f47e7d064816b0d3c1fcd3634dada4a967bac827b8813853e49349442ea3ebc")
    #endif
    nonisolated static let downloadSize = "about 140 MB"

    private(set) var engine: Engine = .missing
    /// 0…1 while files are being converted.
    private(set) var progress: Double?
    private var formats: [String: FileFormat] = [:]

    @ObservationIgnored let folder: URL
    @ObservationIgnored private var unknown: Set<String> = []
    @ObservationIgnored private var job: Process?
    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(root: URL, finds: Bool = true) {
        folder = root.appendingPathComponent("Filee", isDirectory: true)
        if finds { find() }
    }

    var cli: URL? { if case .ready(let url) = engine { url } else { nil } }
    var ownsEngine: Bool { cli?.path.hasPrefix(folder.path) ?? false }

    nonisolated private static let binary = "Filee.app/Contents/MacOS/filee-cli"

    func find() {
        if case .installing = engine { return }
        let places = [URL(fileURLWithPath: "/Applications"), URL.homeDirectory.appendingPathComponent("Applications"), folder]
        let found = places.map { $0.appendingPathComponent(Self.binary) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
        if found != cli || found == nil { use(found) }
    }

    func use(_ cli: URL?) {
        engine = cli.map(Engine.ready) ?? .missing
        formats = [:]
        unknown = []
    }

    func preview(formats: [String: FileFormat], progress: Double? = nil) {
        engine = .ready(URL(fileURLWithPath: "/usr/bin/true"))
        self.formats = formats
        self.progress = progress
    }

    // MARK: Getting Filee

    func install() async {
        if case .installing = engine { return }
        engine = .installing(0)
        let folder = folder
        do {
            let url = URL(string: "https://github.com/KnifeLemon/Filee/releases/download/v\(Self.version)/Filee-\(Self.version)-\(Self.build.name).tar.gz")!
            let watcher = DownloadWatcher { [weak self] fraction in
                Task { @MainActor in
                    guard let self, case .installing(.some) = self.engine else { return }
                    self.engine = .installing(fraction)
                }
            }
            let (archive, response) = try await URLSession.shared.download(from: url, delegate: watcher)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(reason: "The download failed") }
            engine = .installing(nil)
            try await blocking { try Self.unpack(archive, into: folder) }
            use(folder.appendingPathComponent(Self.binary))
        } catch let failure as Failure {
            engine = .failed(failure.reason)
        } catch {
            engine = .failed("The download failed")
        }
    }

    func uninstall() {
        guard ownsEngine else { return }
        stop()
        try? FileManager.default.removeItem(at: folder)
        engine = .missing
        find()
    }

    nonisolated static func unpack(_ archive: URL, into folder: URL, sha256 expected: String = build.sha256) throws {
        let files = FileManager.default
        defer { try? files.removeItem(at: archive) }
        guard try checksum(archive) == expected else { throw Failure(reason: "The download was damaged, nothing was installed") }
        let staging = folder.deletingLastPathComponent().appendingPathComponent("Filee-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        let tar = try Process.run(URL(fileURLWithPath: "/usr/bin/tar"), arguments: ["-xzf", archive.path, "-C", staging.path, "--strip-components", "1"])
        tar.waitUntilExit()
        // The empty filee.portable beside the app keeps Filee's own data in this folder too.
        guard tar.terminationStatus == 0, files.isExecutableFile(atPath: staging.appendingPathComponent(binary).path) else {
            throw Failure(reason: "The download couldn't be unpacked")
        }
        try? files.removeItem(at: folder)
        try files.moveItem(at: staging, to: folder)
    }

    nonisolated private static func checksum(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Formats

    /// Asks Filee about extensions it hasn't been asked about yet. Takes about half a second for a new one.
    func learn(_ extensions: [String]) async {
        guard let cli else { return }
        let new = Set(extensions.map { $0.lowercased() }).filter { !$0.isEmpty && formats[$0] == nil && !unknown.contains($0) }
        let answers = await withTaskGroup(of: (String, FileFormat?).self) { group in
            for ext in new { group.addTask { (ext, (try? await blocking { Self.ask(cli, about: ext) }) ?? nil) } }
            return await group.reduce(into: [:]) { $0[$1.0] = .some($1.1) }
        }
        guard self.cli == cli else { return }
        for (ext, format) in answers {
            if let format { formats[ext] = format } else { unknown.insert(ext) }
        }
    }

    nonisolated private static func ask(_ cli: URL, about ext: String) -> FileFormat? {
        let task = Process(), output = Pipe()
        task.executableURL = cli
        task.arguments = ["formats", ext, "--json"]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return try? JSONDecoder().decode(FileFormat.self, from: data)
    }

    /// What is known about these files, or nil when one of them can't be converted (or isn't known yet).
    private func known(_ extensions: [String]) -> [FileFormat]? {
        let known = extensions.compactMap { formats[$0.lowercased()] }
        return known.count == extensions.count && !known.isEmpty ? known : nil
    }

    func suggestions(for extensions: [String], limit: Int = 8) -> [String] { known(extensions).map { Formats.suggestions($0, limit: limit) } ?? [] }
    func targets(for extensions: [String]) -> [String] { known(extensions).map(Formats.common) ?? [] }

    // MARK: Converting

    /// Converts one job after the other. Results go next to their originals, or into `fallback` where that isn't possible.
    func convert(_ urls: [URL], to target: String, nextToOriginals: Bool, fallback: URL) async throws -> [URL] {
        let previous = last, started = generation
        let work = Task { () throws -> [URL] in
            await previous?.value
            guard started == generation else { throw CancellationError() }
            return try await run(urls, to: target, nextToOriginals: nextToOriginals, fallback: fallback)
        }
        last = Task { _ = try? await work.value }
        return try await work.value
    }

    private func run(_ urls: [URL], to target: String, nextToOriginals: Bool, fallback: URL) async throws -> [URL] {
        guard let cli else { throw Failure(reason: "Filee isn't installed") }
        // Files that have the format already stay out of it.
        let sources = urls.filter { formats[$0.pathExtension.lowercased()]?.id != target }
        guard !sources.isEmpty else { throw Failure(reason: "Already \(target.uppercased())") }
        let task = Process()
        job = task
        progress = 0
        defer { job = nil; progress = nil }
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in if self?.job === task { self?.progress = fraction } }
        }
        return try await blocking {
            try Self.work(task, cli: cli, sources: sources, target: target, nextToOriginals: nextToOriginals, fallback: fallback, progress: report)
        }
    }

    /// Interrupt instead of terminate: Filee then also stops the programs it started and removes unfinished files.
    func stop() {
        generation += 1
        if let job, job.isRunning { job.interrupt() }
    }

    nonisolated private static let stagingPrefix = "corbel-convert-"

    /// For files that only exist until they are converted.
    nonisolated static func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(stagingPrefix + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Leftovers of conversions that were cut off by a crash.
    nonisolated static func sweep() {
        let files = FileManager.default
        for url in (try? files.contentsOfDirectory(at: files.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix(stagingPrefix) { try? files.removeItem(at: url) }
    }

    nonisolated private static func work(_ task: Process, cli: URL, sources: [URL], target: String, nextToOriginals: Bool, fallback: URL,
                                         progress: @escaping @Sendable (Double) -> Void) throws -> [URL] {
        let files = FileManager.default
        let staging = temporaryFolder()
        let input = staging.appendingPathComponent("in", isDirectory: true), output = staging.appendingPathComponent("out", isDirectory: true)
        try files.createDirectory(at: input, withIntermediateDirectories: true)
        try files.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        // Filee only ever sees copies, so nothing can happen to the originals. On APFS a copy is instant and takes no space.
        var originals: [String: URL] = [:]
        for source in sources {
            let name = ShelfNames.unique(source.lastPathComponent) { originals[$0] != nil }
            try files.copyItem(at: source, to: input.appendingPathComponent(name))
            originals[name] = source
        }

        let out = Pipe(), err = Pipe(), done = DispatchSemaphore(value: 0)
        task.executableURL = cli
        task.arguments = ["convert"] + originals.keys.sorted().map { input.appendingPathComponent($0).path } + ["--to", target, "-o", output.path, "--json"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = out
        task.standardError = err
        try task.run()
        DispatchQueue.global(qos: .utility).async {
            var parser = ConversionProgress(files: sources.count)
            while case let chunk = err.fileHandleForReading.availableData, !chunk.isEmpty {
                parser.consume(chunk)
                progress(parser.fraction)
            }
            done.signal()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        done.wait()
        task.waitUntilExit()

        guard let report = try? JSONDecoder().decode(ConversionReport.self, from: data) else {
            throw task.terminationReason == .uncaughtSignal ? CancellationError() : Failure(reason: "The conversion failed")
        }
        var results: [URL] = []
        for file in report.files where file.state == "done" {
            let original = originals[URL(fileURLWithPath: file.source).lastPathComponent]
            for path in file.outputs ?? [] {
                let made = URL(fileURLWithPath: path)
                let home = nextToOriginals ? original?.deletingLastPathComponent() : nil
                results.append(try place(made, in: home, or: fallback))
            }
        }
        if results.isEmpty {
            if report.files.contains(where: { $0.state == "cancelled" }) { throw CancellationError() }
            throw Failure(reason: "Couldn't make \(target.uppercased()) from this")
        }
        return results
    }

    /// Never replaces a file. macOS can deny access to a folder, a disk can be read-only: then the shelf's own folder takes it.
    nonisolated private static func place(_ file: URL, in folder: URL?, or fallback: URL) throws -> URL {
        let files = FileManager.default
        func move(to folder: URL) throws -> URL {
            let name = ShelfNames.unique(file.lastPathComponent) { files.fileExists(atPath: folder.appendingPathComponent($0).path) }
            let target = folder.appendingPathComponent(name)
            try files.moveItem(at: file, to: target)
            return target
        }
        if let folder, let moved = try? move(to: folder) { return moved }
        try files.createDirectory(at: fallback, withIntermediateDirectories: true)
        return try move(to: fallback)
    }
}

private final class DownloadWatcher: NSObject, URLSessionTaskDelegate {
    private let report: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [report] progress, _ in report(progress.fractionCompleted) }
    }
}
