import AppKit
import CorbelCore
import Observation
import SwiftUI

/// Now Playing for every app. Since macOS 15.4 only Apple's own binaries may read it, so a bundled helper
/// (ungive/mediaremote-adapter, BSD-3) runs inside /usr/bin/perl and streams changes as JSON lines.
@MainActor @Observable
final class MediaService {
    private(set) var song: NowPlaying?
    private(set) var artwork: NSImage?
    private(set) var tint: Color = .white
    /// Stays true for a while after pausing so the island doesn't blink between songs.
    private(set) var isActive = false
    private(set) var isAvailable = true

    @ObservationIgnored var onTrackChange: (NowPlaying) -> Void = { _ in }
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var restarts = 0
    @ObservationIgnored private var fade: DispatchWorkItem?
    @ObservationIgnored private let parser = StreamParser()

    enum Command: Int { case toggle = 2, next = 4, previous = 5 }

    private static var helper: (script: String, framework: String)? {
        guard let script = Bundle.main.path(forResource: "mediaremote-adapter", ofType: "pl"),
              let frameworks = Bundle.main.privateFrameworksPath else { return nil }
        let framework = frameworks + "/MediaRemoteAdapter.framework"
        return FileManager.default.fileExists(atPath: framework) ? (script, framework) : nil
    }

    func start() {
        guard process == nil else { return }
        guard let helper = Self.helper else { isAvailable = false; return }
        // After a crash the old helper has no parent any more and would wait for the next song forever.
        if let sweep = try? Process.run(URL(fileURLWithPath: "/usr/bin/pkill"), arguments: ["-P", "1", "-f", helper.framework]) { sweep.waitUntilExit() }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [helper.script, helper.framework, "stream", "--micros", "--debounce=80"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        parser.reset()
        pipe.fileHandleForReading.readabilityHandler = { [parser, weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            guard let update = parser.feed(data) else { return }
            DispatchQueue.main.async { self?.apply(update) }
        }
        task.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { self?.helperEnded(ended) }
        }
        do {
            try task.run()
            process = task
        } catch {
            isAvailable = false
        }
    }

    func stop() {
        let task = process
        process = nil
        task?.terminate()
        song = nil
        artwork = nil
        isActive = false
    }

    private func helperEnded(_ task: Process) {
        guard process === task else { return }
        process = nil
        song = nil
        isActive = false
        restarts += 1
        guard restarts <= 5 else { isAvailable = false; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + pow(2, Double(restarts))) { [weak self] in self?.start() }
    }

    private func apply(_ update: StreamParser.Update) {
        let previous = song
        song = update.song
        if update.artworkChanged {
            artwork = update.artwork.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            tint = update.tint.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .white
        }
        fade?.cancel()
        if update.song?.isPlaying == true {
            restarts = 0
            isActive = true
        } else if isActive {
            let work = DispatchWorkItem { [weak self] in self?.isActive = false }
            fade = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (update.song == nil ? 1.5 : 20), execute: work)
        }
        if let song, song.isPlaying, previous != nil, !song.isSameTrack(as: previous) {
            // Covers arrive a beat after the title.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, let now = self.song, now.isSameTrack(as: song) else { return }
                onTrackChange(now)
            }
        }
    }

    func send(_ command: Command) {
        if command == .toggle, var current = song {
            // Answer the click right away; the stream confirms a moment later.
            current.elapsed = current.position(at: Date())
            current.timestamp = Date()
            current.isPlaying.toggle()
            song = current
        }
        run(["send", String(command.rawValue)])
    }

    func seek(to seconds: TimeInterval) {
        song?.elapsed = seconds
        song?.timestamp = Date()
        run(["seek", String(Int(seconds * 1_000_000))])
    }

    private func run(_ arguments: [String]) {
        guard let helper = Self.helper else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [helper.script, helper.framework] + arguments
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
    }

    func openPlayer() {
        guard let id = song?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Used by the snapshot renderer.
    func preview(song: NowPlaying, artwork: NSImage, tint: Color) {
        self.song = song
        self.artwork = artwork
        self.tint = tint
        isActive = true
    }
}

/// Runs on the pipe's queue: JSON, base64 and image decoding never touch the main thread.
private final class StreamParser: @unchecked Sendable {
    struct Update {
        var song: NowPlaying?
        var artworkChanged = false
        var artwork: CGImage?
        var tint: RGB?
    }

    private let lock = NSLock()
    private var lines = LineBuffer()
    private var decoder = NowPlayingDecoder()
    private var artworkID: Int?

    func reset() {
        lock.withLock {
            lines = LineBuffer()
            decoder = NowPlayingDecoder()
            artworkID = nil
        }
    }

    func feed(_ data: Data) -> Update? {
        lock.withLock {
            let accepted = lines.append(data).filter { decoder.consume($0) }
            guard !accepted.isEmpty else { return nil }
            var update = Update(song: decoder.current)
            let encoded = decoder.artworkBase64
            let id = encoded?.hashValue
            if id != artworkID {
                artworkID = id
                update.artworkChanged = true
                if let encoded, let bytes = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) {
                    update.artwork = Thumbnail.make(from: bytes, maxPixel: 320)
                    update.tint = update.artwork.map(Thumbnail.tint)
                }
            }
            return update
        }
    }
}

enum Thumbnail {
    /// Decodes straight to the needed size; the full bitmap never exists in memory.
    static func make(from data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    static func tint(of image: CGImage) -> RGB {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return Palette.tint(rgba: pixels)
    }
}
