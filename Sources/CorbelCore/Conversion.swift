import Foundation

/// What Filee says about one file format (`filee formats <ext> --json`).
public struct FileFormat: Decodable, Equatable, Sendable {
    public var id: String
    public var category: String
    /// Formats this one can become right now, with the engines on this Mac.
    public var targets: [String]

    public init(id: String, category: String, targets: [String]) {
        self.id = id
        self.category = category
        self.targets = targets
    }
}

public enum Formats {
    /// What people usually want, by kind of file. Everything else is one menu further away.
    static let favorites: [String: [String]] = [
        "image": ["jpg", "png", "webp", "heic", "pdf", "avif", "gif", "tiff", "ico"],
        "vector": ["png", "svg", "pdf", "jpg", "webp", "eps"],
        "pdf": ["docx", "jpg", "png", "txt", "xlsx", "pptx", "md", "epub", "html"],
        "document": ["pdf", "docx", "txt", "md", "html", "odt", "epub", "rtf", "jpg"],
        "hwp": ["pdf", "docx", "hwpx", "txt", "md", "html"],
        "spreadsheet": ["xlsx", "csv", "pdf", "json", "ods", "html", "md", "txt", "tsv"],
        "presentation": ["pdf", "pptx", "jpg", "png", "docx", "odp", "txt"],
        "text": ["pdf", "docx", "html", "md", "txt", "epub", "odt", "rtf", "png"],
        "data": ["json", "csv", "xlsx", "yaml", "xml", "toml", "txt", "pdf"],
        "ebook": ["epub", "pdf", "mobi", "azw3", "docx", "txt", "html", "md"],
        "video": ["mp4", "gif", "mp3", "mov", "webm", "mkv", "m4a", "wav", "jpg"],
        "audio": ["mp3", "m4a", "wav", "flac", "ogg", "aac", "opus", "aiff"],
        "archive": ["zip", "7z", "tar", "tgz"],
        "subtitle": ["srt", "vtt", "ass", "txt"],
        "font": ["ttf", "otf", "woff2", "woff"],
        "cad": ["dxf", "pdf", "svg", "png"],
        "model3d": ["stl", "obj", "glb", "3mf", "ply"],
        "geo": ["geojson", "kml", "gpx", "csv"],
    ]

    /// Formats every one of these files can become. A file that already has the format doesn't rule it out,
    /// so a JPG and a PNG dragged together still offer JPG.
    public static func common(_ formats: [FileFormat]) -> [String] {
        guard let first = formats.first else { return [] }
        let candidates = first.targets + (first.targets.contains(first.id) ? [] : [first.id])
        return candidates.filter { target in
            formats.allSatisfy { $0.id == target || $0.targets.contains(target) } && formats.contains { $0.id != target }
        }
    }

    public static func suggestions(_ formats: [FileFormat], limit: Int) -> [String] {
        let possible = common(formats)
        var picked: [String] = []
        for target in formats.flatMap({ favorites[$0.category] ?? [] }) + possible where possible.contains(target) && !picked.contains(target) {
            picked.append(target)
            if picked.count == limit { break }
        }
        return picked
    }
}

/// The JSON document `filee convert --json` prints when it is done.
public struct ConversionReport: Decodable, Equatable, Sendable {
    public struct File: Decodable, Equatable, Sendable {
        public var source: String
        public var state: String
        public var outputs: [String]?
        public var error: String?
    }

    public var files: [File]
}

/// Progress lines on stderr, averaged over all files of the job.
public struct ConversionProgress: Sendable {
    private struct Line: Decodable { var event: String; var source: String?; var fraction: Double? }

    private let count: Int
    private var buffer = Data()
    private var fractions: [String: Double] = [:]

    public init(files: Int) { count = max(1, files) }

    public var fraction: Double { min(1, fractions.values.reduce(0, +) / Double(count)) }

    /// Takes output as it arrives, which can end in the middle of a line.
    public mutating func consume(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<end]
            buffer = Data(buffer[buffer.index(after: end)...])
            guard let event = try? JSONDecoder().decode(Line.self, from: Data(line)), let source = event.source else { continue }
            if event.event == "file" { fractions[source] = 1 } else if let fraction = event.fraction { fractions[source] = min(1, max(0, fraction)) }
        }
    }
}
