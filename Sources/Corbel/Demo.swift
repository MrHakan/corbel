import AppKit
import CorbelCore
import SwiftUI

/// A model full of made-up things, for the previews in the settings and for `--snapshot`. None of its services run.
@MainActor
enum Demo {
    static let formats = ["heic": FileFormat(id: "heic", category: "image", targets: ["png", "jpg", "webp", "tiff", "gif", "ico", "avif", "pdf"])]

    static func model() -> AppModel {
        let files = FileManager.default.temporaryDirectory.appendingPathComponent("corbel-demo", isDirectory: true)
        try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        let shelf = ShelfStore(root: files, persists: false)
        let model = AppModel(prefs: Prefs(store: MemoryDefaults()), shelf: shelf)
        shelf.converter.preview(formats: formats)
        model.media.preview(song: NowPlaying(title: "Slow Light", artist: "Northern Rooms", album: "Interiors", isPlaying: true,
                                             duration: 254, elapsed: 97), artwork: NSImage(data: png) ?? NSImage(), tint: tint)
        model.power.preview(.init(percent: 82, isPluggedIn: false, isCharging: false))
        model.battery.preview(temperature: 31, health: 99, cycles: 42, chargeLimit: 80)
        model.awake.preview(.init())
        model.weather.preview(weather, place: place)
        model.calendar.preview([event])
        for (name, data) in [("Quarterly report.pdf", pdf), ("Cover.png", png), ("Notes.txt", Data("Ship it".utf8)), ("Budget.csv", Data("a,b".utf8))] {
            let url = files.appendingPathComponent(name)
            try? data.write(to: url)
            model.shelf.add([url])
        }
        model.clipboard.preview([
            Clip(content: .text("Thanks for the notes. I moved the summary to the top and cut the second table."), sourceBundleID: "com.apple.mail", isPinned: true),
            Clip(content: .link(URL(string: "https://developer.apple.com/design/human-interface-guidelines")!), sourceBundleID: "com.apple.Safari"),
            Clip(content: .color(hex: "#7C93F4")),
            Clip(content: .image(png), sourceBundleID: "com.apple.Preview"),
            Clip(content: .text("git switch -c feature/island"), sourceBundleID: "com.apple.Terminal"),
        ])
        return model
    }

    static let weather = Weather(temperature: 18.4, high: 21, low: 13, code: 2, isDay: true)
    static let place = Place(id: 1, name: "Lisbon", latitude: 0, longitude: 0)
    static var event: Upcoming {
        Upcoming(id: "1", title: "Design review", start: Date().addingTimeInterval(24 * 60), end: Date().addingTimeInterval(84 * 60),
                 color: Color(red: 0.45, green: 0.70, blue: 1), meeting: URL(string: "https://meet.google.com/abc"))
    }

    // Made once: the settings use them every time they open.
    private static let png = pngData(coverArt())
    private static let tint = tint(of: png)
    private static let pdf = pdfData()

    private static func coverArt() -> NSImage {
        NSImage(size: NSSize(width: 320, height: 320), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.72, blue: 0.52, alpha: 1), NSColor(red: 0.72, green: 0.38, blue: 0.55, alpha: 1),
                                NSColor(red: 0.20, green: 0.18, blue: 0.38, alpha: 1)])?.draw(in: rect, angle: -65)
            for i in 0..<5 {
                NSColor.white.withAlphaComponent(0.10 + Double(i) * 0.05).setStroke()
                let path = NSBezierPath(ovalIn: NSRect(x: 60 + i * 18, y: 40 + i * 22, width: 200 - i * 24, height: 200 - i * 24))
                path.lineWidth = 3
                path.stroke()
            }
            return true
        }
    }

    private static func pngData(_ image: NSImage) -> Data {
        image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) } ?? Data()
    }

    private static func tint(of png: Data) -> Color {
        guard let image = Thumbnail.make(from: png, maxPixel: 64) else { return .white }
        let rgb = Thumbnail.tint(of: image)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private static func pdfData() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 420, height: 560)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        context.beginPDFPage(nil)
        context.setFillColor(gray: 0.15, alpha: 1)
        context.fill(CGRect(x: 48, y: 470, width: 210, height: 22))
        context.setFillColor(gray: 0.72, alpha: 1)
        for line in 0..<12 { context.fill(CGRect(x: 48, y: 420 - line * 26, width: line % 4 == 3 ? 190 : 324, height: 9)) }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}

/// Settings that are forgotten again.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}
