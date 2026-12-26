import AppKit
import Carbon.HIToolbox
import CorbelCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let prefs = Prefs()
    private lazy var model = AppModel(prefs: prefs, shelf: ShelfStore())
    private lazy var islands = IslandManager(model: model)
    private var hotKeys: HotKeys?
    private var statusItem: NSStatusItem?
    private var settings: NSWindow?
    private var termination: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openSettings = { [weak self] in self?.showSettings() }
        model.startServices()
        islands.start()
        updateStatusItem()
        observePrefs()

        let keys = HotKeys()
        keys.register(kVK_ANSI_N) { [weak self] in self?.islands.current?.toggle(nil) }
        keys.register(kVK_ANSI_V) { [weak self] in self?.islands.current?.toggle(.clipboard) }
        keys.register(kVK_ANSI_S) { [weak self] in self?.islands.current?.toggle(.shelf) }
        hotKeys = keys

        // `kill` would otherwise skip applicationWillTerminate and leave the music helper running.
        // An empty handler instead of SIG_IGN, because child processes inherit ignored signals.
        signal(SIGTERM) { _ in }
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        termination = source

        NotificationCenter.default.addObserver(forName: .openIsland, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.islands.current?.expand() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model.stopServices() }

    /// Opening the app again is the way back to the settings when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// corbel://open?tab=shelf, corbel://close, corbel://timer?minutes=25, corbel://timer/stop, corbel://settings
    /// Any web page can call these, so none of them reads, sends or deletes anything.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let value = { (name: String) in query.first { $0.name == name }?.value }
            switch url.host() {
            case "open": islands.current?.expand(value("tab").flatMap(Tab.init(rawValue:)))
            case "close": islands.collapseAll()
            case "timer" where url.path() == "/stop": model.cancelTimer()
            case "timer": model.startTimer(minutes: min(600, max(0.1, value("minutes").flatMap(Double.init) ?? 25)))
            case "settings": showSettings()
            default: break
            }
        }
    }

    // MARK: Settings

    private func observePrefs() {
        withObservationTracking {
            _ = (prefs.music, prefs.clipboard, prefs.calendar, prefs.weather, prefs.place, prefs.fahrenheit)
            _ = (prefs.replaceSystemHUD, prefs.eyeBreaks, prefs.allDisplays, prefs.menuBarIcon)
            _ = (prefs.heatPause, prefs.heatLimit)
            _ = (prefs.awakeForAgents, prefs.nonStop, prefs.darkAngle)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.model.applyPrefs()
                self.islands.rebuild()
                self.updateStatusItem()
                self.observePrefs()
            }
        }
    }

    private func showSettings() {
        if settings == nil {
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Corbel Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            // Dark like the island it is about.
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    /// The settings are rarely open; their views don't need to stay in memory.
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === settings else { return }
        DispatchQueue.main.async { [weak self] in
            self?.settings?.contentView = nil
            self?.settings = nil
        }
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        guard prefs.menuBarIcon else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Corbel")
        let menu = NSMenu()
        menu.addAction("Open Island") { [weak self] in self?.islands.current?.expand() }
        menu.addAction("Shelf") { [weak self] in self?.islands.current?.expand(.shelf) }
        menu.addAction("Clipboard") { [weak self] in self?.islands.current?.expand(.clipboard) }
        menu.addItem(.separator())
        menu.addAction("Settings…", key: ",") { [weak self] in self?.showSettings() }
        menu.addAction("Quit Corbel", key: "q") { NSApp.terminate(nil) }
        item.menu = menu
        statusItem = item
    }
}
