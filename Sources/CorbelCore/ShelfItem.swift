import Foundation

/// A file parked on the shelf. The original is referenced, never moved or copied; a bookmark keeps track of it
/// when it is renamed or moved in the meantime.
public struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var url: URL
    public var bookmark: Data?
    public var added: Date

    public init(id: UUID = UUID(), url: URL, bookmark: Data? = nil, added: Date = Date()) {
        self.id = id
        self.url = url
        self.bookmark = bookmark
        self.added = added
    }

    public var name: String { url.lastPathComponent }
}

public enum ShelfNames {
    /// "photo.jpg", "photo 2.jpg", … the first name that isn't taken.
    public static func unique(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
            if !isTaken(candidate) { return candidate }
            n += 1
        }
    }

    /// A readable, filesystem-safe name for dropped text or links.
    public static func fromText(_ text: String, ext: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let safe = line.map { "/:\\".contains($0) ? "-" : $0 }
        let stem = String(safe).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "."))).prefix(40)
        return (stem.isEmpty ? "Snippet" : stem.trimmingCharacters(in: .whitespaces)) + "." + ext
    }
}
