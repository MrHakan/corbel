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
            let model = Demo.model()
            let presenter = IslandPresenter(model: model, metrics: metrics)
            setup(model, presenter)
            write(Scene(model: model, presenter: presenter, size: size), size: size, to: folder.appendingPathComponent(name + ".png"))
        }
        shot("idle", short) { model, _ in model.prefs.music = false }
        shot("music", short) { _, _ in }
        shot("timer", short) { model, _ in model.startTimer(minutes: 25) }
        shot("volume", short) { model, _ in model.show(.level(Level(kind: .volume, value: 0.62))) }
        shot("hot", short) { model, _ in
            model.show(.notice(Notice(symbol: "thermometer.high", tint: .orange, title: "Charging paused", detail: "Battery 36°")))
        }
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
            model.shelf.converter.preview(formats: Demo.formats, progress: 0.42)
            (presenter.isExpanded, presenter.tab) = (true, .shelf)
        }
        shot("converting-closed", short) { model, _ in model.shelf.converter.preview(formats: Demo.formats, progress: 0.42) }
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
        shot("tools-agents", tall) { model, presenter in
            (model.prefs.awakeForAgents, model.prefs.nonStop) = (true, true)
            model.awake.preview(.init(followsAgents: true, nonStop: true), agents: [.hermes])
            (presenter.isExpanded, presenter.tab) = (true, .tools)
        }
        shot("tools-idle", tall) { _, presenter in (presenter.isExpanded, presenter.tab) = (true, .tools) }
        shot("floating-music", short, plain) { _, _ in }
        shot("floating-home", tall, plain) { _, presenter in presenter.isExpanded = true }
        for page in SettingsPage.allCases {
            let model = Demo.model()
            (model.prefs.calendar, model.prefs.weather, model.prefs.place) = (true, true, Demo.place)
            (model.prefs.heatPause, model.prefs.awakeForAgents, model.prefs.nonStop) = (true, true, true)
            model.awake.preview(.init(followsAgents: true, nonStop: true), agents: [.hermes])
            write(SettingsView(model: model, page: page), size: SettingsView.size, to: folder.appendingPathComponent("settings-\(page.rawValue).png"))
        }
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
}
