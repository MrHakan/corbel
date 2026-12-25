import Foundation

/// What the system-wide media session is doing right now.
public struct NowPlaying: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var bundleID: String
    public var isPlaying: Bool
    public var duration: TimeInterval?
    public var elapsed: TimeInterval
    public var timestamp: Date
    public var rate: Double

    public init(title: String, artist: String = "", album: String = "", bundleID: String = "", isPlaying: Bool,
                duration: TimeInterval? = nil, elapsed: TimeInterval = 0, timestamp: Date = Date(), rate: Double = 1) {
        self.title = title
        self.artist = artist
        self.album = album
        self.bundleID = bundleID
        self.isPlaying = isPlaying
        self.duration = duration
        self.elapsed = elapsed
        self.timestamp = timestamp
        self.rate = rate
    }

    /// Players report a position once and a rate; everything in between is extrapolated, never polled.
    public func position(at date: Date) -> TimeInterval {
        let moving = isPlaying ? max(0, date.timeIntervalSince(timestamp)) * (rate > 0 ? rate : 1) : 0
        let value = max(0, elapsed + moving)
        guard let duration, duration > 0 else { return value }
        return min(value, duration)
    }

    public func isSameTrack(as other: NowPlaying?) -> Bool {
        guard let other else { return false }
        return title == other.title && artist == other.artist && album == other.album
    }
}

/// Folds the JSON lines printed by `mediaremote-adapter stream --micros` into a full state.
/// Lines are either complete snapshots or diffs in which `null` means "this key is gone".
public struct NowPlayingDecoder {
    private var payload: [String: Any] = [:]

    public init() {}

    /// Returns false when the line isn't a data message.
    @discardableResult
    public mutating func consume(_ line: Data) -> Bool {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              message["type"] as? String == "data",
              let update = message["payload"] as? [String: Any] else { return false }
        if message["diff"] as? Bool != true { payload.removeAll() }
        for (key, value) in update {
            if value is NSNull { payload[key] = nil } else { payload[key] = value }
        }
        return true
    }

    public var current: NowPlaying? {
        guard let title = payload["title"] as? String, !title.isEmpty else { return nil }
        let micros = { (key: String) -> Double? in (payload[key] as? NSNumber).map { $0.doubleValue / 1_000_000 } }
        let owner = payload["parentApplicationBundleIdentifier"] as? String ?? payload["bundleIdentifier"] as? String
        return NowPlaying(
            title: title,
            artist: payload["artist"] as? String ?? "",
            album: payload["album"] as? String ?? "",
            bundleID: owner ?? "",
            isPlaying: payload["playing"] as? Bool ?? false,
            duration: micros("durationMicros").flatMap { $0 > 0 ? $0 : nil },
            elapsed: micros("elapsedTimeMicros") ?? 0,
            timestamp: micros("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? Date(),
            rate: (payload["playbackRate"] as? NSNumber)?.doubleValue ?? 1
        )
    }

    public var artworkBase64: String? { payload["artworkData"] as? String }
}

/// Splits a byte stream into lines, whatever sizes the pipe delivers.
public struct LineBuffer {
    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            if !line.isEmpty { lines.append(Data(line)) }
            buffer = Data(buffer[buffer.index(after: newline)...])
        }
        return lines
    }
}
