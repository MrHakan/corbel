import AppKit
import CorbelCore
import SwiftUI

/// `Corbel --snapshot <folder>` draws every state with made-up data: README images and a quick visual check
/// without touching the real screen, clipboard or music.
@MainActor
enum Snapshots {
    private nonisolated static let notch = NotchMetrics(width: 186, height: 32, hasNotch: true)
    private nonisolated static let plain = NotchMetrics(width: 180, height: 24, hasNotch: false)

    static func render(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let short = CGSize(width: 760, height: 130), tall = CGSize(width: 760, height: 270)
        func shot(_ name: String, _ size: CGSize, _ metrics: NotchMetrics = notch, _ setup: (AppModel, IslandPresenter) -> Void) {
            let model = demoModel()
            let presenter = IslandPresenter(model: model, metrics: metrics)
            setup(model, presenter)
            write(Scene(model: model, presenter: presenter, size: size), size: size, to: folder.appendingPathComponent(name + ".png"))
        }
        shot("idle", short) { model, _ in model.prefs.music = false }
        shot("music", short) { _, _ in }
        shot("timer", short) { model, _ in model.startTimer(minutes: 25) }
        shot("volume", short) { model, _ in model.show(.level(Level(kind: .volume, value: 0.62))) }
        shot("notice", short) { model, _ in
            model.show(.notice(Notice(symbol: "calendar", tint: Color(red: 0.45, green: 0.70, blue: 1), title: "Design review", detail: "in 5 min",
                                      link: URL(string: "https://meet.google.com/abc"))))
        }
        shot("home", tall) { _, presenter in presenter.isExpanded = true }
        shot("today", tall) { model, presenter in
            model.prefs.music = false
            model.calendar.preview([])
            presenter.isExpanded = true
        }
        shot("shelf", tall) { model, presenter in
            model.shelf.selection = Set(model.shelf.items.prefix(2).map(\.id))
            (presenter.isExpanded, presenter.tab) = (true, .shelf)
        }
        shot("convert", tall) { model, presenter in
            (presenter.isExpanded, presenter.tab, presenter.isDropTargeted) = (true, .shelf, true)
            (presenter.dragExtensions, presenter.dropZone) = (["heic"], .format("jpg"))
        }
        shot("converting", tall) { model, presenter in
            model.shelf.converter.preview(formats: demoFormats, progress: 0.42)
            (presenter.isExpanded, presenter.tab) = (true, .shelf)
        }
        shot("converting-closed", short) { model, _ in model.shelf.converter.preview(formats: demoFormats, progress: 0.42) }
        shot("converted", short) { model, _ in
            model.show(.notice(Notice(symbol: "checkmark", title: "Holiday.jpg", detail: "Converted", link: URL(fileURLWithPath: "/tmp/Holiday.jpg"), linkTitle: "Show")))
        }
        shot("shelf-empty", tall) { model, presenter in
            model.shelf.remove(model.shelf.items)
            (presenter.isExpanded, presenter.tab, presenter.isDropTargeted) = (true, .shelf, true)
        }
        shot("clipboard", tall) { _, presenter in (presenter.isExpanded, presenter.tab) = (true, .clipboard) }
        shot("tools", tall) { model, presenter in
            model.startTimer(minutes: 25)
            (presenter.isExpanded, presenter.tab) = (true, .tools)
        }
        shot("tools-idle", tall) { _, presenter in (presenter.isExpanded, presenter.tab) = (true, .tools) }
        shot("floating-music", short, plain) { _, _ in }
        shot("floating-home", tall, plain) { _, presenter in presenter.isExpanded = true }
    }

    private static func write(_ view: some View, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        // Thumbnails and transitions need a moment of run loop.
        RunLoop.main.run(until: Date().addingTimeInterval(0.9))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.lastPathComponent)")
    }

    private struct Scene: View {
        let model: AppModel
        let presenter: IslandPresenter
        let size: CGSize

        var body: some View {
            IslandView(model: model, presenter: presenter)
                .frame(width: size.width, height: size.height)
                .background {
                    LinearGradient(colors: [Color(red: 0.71, green: 0.73, blue: 0.77), Color(red: 0.43, green: 0.45, blue: 0.51)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
    }

    // MARK: Demo data

    private static let demoFormats = ["heic": FileFormat(id: "heic", category: "image", targets: ["png", "jpg", "webp", "tiff", "gif", "ico", "avif", "pdf"])]

    private static func demoModel() -> AppModel {
        let store = UserDefaults(suiteName: "corbel.snapshot")!
        store.removePersistentDomain(forName: "corbel.snapshot")
        let files = FileManager.default.temporaryDirectory.appendingPathComponent("corbel-demo", isDirectory: true)
        try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        let shelf = ShelfStore(root: files, persists: false)
        let model = AppModel(prefs: Prefs(store: store), shelf: shelf)
        shelf.converter.preview(formats: demoFormats)
        let cover = coverArt(), png = pngData(cover)
        model.media.preview(song: NowPlaying(title: "Slow Light", artist: "Northern Rooms", album: "Interiors", isPlaying: true,
                                             duration: 254, elapsed: 97), artwork: cover, tint: tint(of: png))
        model.power.preview(.init(percent: 82, isPluggedIn: false, isCharging: false))
        model.weather.preview(Weather(temperature: 18.4, high: 21, low: 13, code: 2, isDay: true), place: Place(id: 1, name: "Lisbon", latitude: 0, longitude: 0))
        model.calendar.preview([Upcoming(id: "1", title: "Design review", start: Date().addingTimeInterval(24 * 60), end: Date().addingTimeInterval(84 * 60),
                                         color: Color(red: 0.45, green: 0.70, blue: 1), meeting: URL(string: "https://meet.google.com/abc"))])
        for (name, data) in [("Quarterly report.pdf", pdfData()), ("Cover.png", png), ("Notes.txt", Data("Ship it".utf8)), ("Budget.csv", Data("a,b".utf8))] {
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
