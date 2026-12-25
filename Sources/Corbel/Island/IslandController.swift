import AppKit
import CorbelCore
import SwiftUI
import UniformTypeIdentifiers

/// Owns the panel on one display: sizes it to the island, opens and closes it, takes drops.
@MainActor
final class IslandController: IslandHostDelegate {
    let presenter: IslandPresenter
    private let model: AppModel
    private let panel = IslandPanel()
    private let host: IslandHostView
    private var screenFrame: CGRect

    private var pending: DispatchWorkItem?
    private var settle: DispatchWorkItem?
    private var retirement: DispatchWorkItem?
    private var clickAway: Any?
    private var isMenuOpen = false
    private var menuObservers: [NSObjectProtocol] = []
    private var isGone = false
    private(set) var openedByDrag = false

    init(screen: NSScreen, model: AppModel) {
        self.model = model
        screenFrame = screen.frame
        presenter = IslandPresenter(model: model, metrics: Self.metrics(of: screen))
        host = IslandHostView(content: IslandView(model: model, presenter: presenter))
        host.delegate = self
        panel.contentView = host
        presenter.close = { [weak self] in self?.collapse() }
        watchMenus()
        applyLayout(animated: false)
        observeLayout()
        panel.orderFrontRegardless()
    }

    func tearDown() {
        isGone = true
        pending?.cancel()
        settle?.cancel()
        retirement?.cancel()
        stopClickAway()
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        panel.orderOut(nil)
        panel.contentView = nil
    }

    static func metrics(of screen: NSScreen) -> NotchMetrics {
        .measure(screenWidth: screen.frame.width, safeTop: screen.safeAreaInsets.top, left: screen.auxiliaryTopLeftArea,
                 right: screen.auxiliaryTopRightArea, menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY)
    }

    func update(screen: NSScreen) {
        screenFrame = screen.frame
        presenter.metrics = Self.metrics(of: screen)
        applyLayout(animated: false)
        panel.orderFrontRegardless()
    }

    var windowNumber: Int { panel.windowNumber }

    // MARK: Window size follows the island

    private func observeLayout() {
        withObservationTracking { _ = presenter.layout } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isGone else { return }
                self.applyLayout(animated: true)
                self.observeLayout()
            }
        }
    }

    private func frame(for layout: IslandLayout) -> CGRect {
        let layout = presenter.isPrepared ? IslandLayout(phase: .expanded, metrics: presenter.metrics) : layout
        let margin: CGFloat = presenter.isPrepared || presenter.phase == .notice ? 44 : 8
        let width = layout.size.width + margin * 2, height = layout.size.height + layout.offset + margin
        return CGRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height, width: width, height: height)
    }

    /// Grow first, shrink last: the window is always at least as big as the animating island and never
    /// covers more of the screen than it needs once things are still.
    private func applyLayout(animated: Bool) {
        settle?.cancel()
        let layout = presenter.layout
        let target = frame(for: layout)
        panel.mayBecomeKey = presenter.isExpanded
        guard animated else { return place(target, layout) }
        place(panel.frame.union(target), layout)
        let work = DispatchWorkItem { [weak self] in self?.place(target, layout) }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func place(_ frame: CGRect, _ layout: IslandLayout) {
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // Includes the strip above a floating island, so the pointer can rest at the very top of the screen.
        host.islandRect = CGRect(x: (frame.width - layout.size.width) / 2, y: frame.height - layout.offset - layout.size.height,
                                 width: layout.size.width, height: layout.size.height + layout.offset)
    }

    /// The island in screen coordinates.
    private var islandOnScreen: CGRect {
        let layout = presenter.layout
        return CGRect(x: screenFrame.midX - layout.size.width / 2, y: screenFrame.maxY - layout.offset - layout.size.height,
                      width: layout.size.width, height: layout.size.height + layout.offset)
    }

    // MARK: Opening and closing

    /// Builds the open island out of sight and gives the window its room first. Doing that while the island is
    /// already moving costs the first four or five frames, which is exactly where the eye notices.
    private func prepare() {
        retirement?.cancel()
        guard !presenter.isPrepared else { return }
        presenter.isPrepared = true
        settle?.cancel()
        place(frame(for: presenter.layout), presenter.layout)
        host.layoutSubtreeIfNeeded()
    }

    /// The counterpart, once the island has been closed and left alone for a moment.
    private func retire() {
        retirement?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !presenter.isExpanded, !presenter.isHovering else { return }
            presenter.isPrepared = false
            applyLayout(animated: false)
        }
        retirement = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    func expand(_ tab: Tab? = nil, byShortcut: Bool = false) {
        pending?.cancel()
        if let tab, model.tabs.contains(tab) { presenter.tab = tab }
        if !model.tabs.contains(presenter.tab) { presenter.tab = .home }
        guard !presenter.isExpanded else { return }
        model.dismissPeek()
        model.clipboard.checkPermission()
        prepare()
        presenter.isExpanded = true
        startClickAway()
        pointerMoved()
        if byShortcut, presenter.tab == .clipboard {
            panel.mayBecomeKey = true
            panel.makeKey()
            presenter.focusSearch += 1
        }
    }

    func collapse() {
        pending?.cancel()
        openedByDrag = false
        stopClickAway()
        guard presenter.isExpanded else { return }
        presenter.isExpanded = false
        presenter.focusSearch = 0
        retire()
        presenter.isDropTargeted = false
        presenter.dropZone = .shelf
        // Only leaving the screen hands the keyboard back to the app the user was typing in.
        if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
    }

    func toggle(_ tab: Tab?) {
        if presenter.isExpanded, tab == nil || presenter.tab == tab { collapse() }
        else if presenter.isExpanded, let tab { presenter.tab = tab }
        else { expand(tab, byShortcut: true) }
    }

    private func after(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated(action) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func pointerEntered() {
        pending?.cancel()
        if presenter.phase != .notice { prepare() }
        presenter.isHovering = true
        guard !presenter.isExpanded else { return }
        presenter.tap()
        // Notices have buttons of their own; opening would pull them away from under the pointer.
        guard model.prefs.openGesture == .hover, presenter.phase != .notice else { return }
        after(0.14) { [weak self] in
            guard let self, presenter.isHovering, NSEvent.pressedMouseButtons == 0 else { return }
            expand()
        }
    }

    func pointerExited() {
        presenter.isHovering = false
        guard presenter.isExpanded else { pending?.cancel(); return retire() }
        after(0.35) { [weak self] in self?.closeIfAway() }
    }

    /// The camera is a wall for the pointer while the island is open: it slides along the edge instead of vanishing.
    func pointerMoved() {
        guard presenter.isExpanded, NSEvent.pressedMouseButtons == 0,
              let exit = presenter.metrics.wayOut(from: NSEvent.mouseLocation, screen: screenFrame),
              // With a display above this one, the way up leads through here.
              !NSScreen.screens.contains(where: { $0.frame.minY >= screenFrame.maxY - 1 && $0.frame.minX < exit.x && $0.frame.maxX > exit.x }) else { return }
        // macOS ignores the mouse for a quarter of a second after an app has moved the pointer. Someone sliding along the
        // edge touches it all the time and would be stuck there.
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
        CGWarpMouseCursorPosition(CGPoint(x: exit.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - exit.y))
    }

    private func closeIfAway() {
        guard !isMenuOpen, !presenter.isDropTargeted, !islandOnScreen.contains(NSEvent.mouseLocation) else { return }
        collapse()
    }

    func swiped(down: Bool) {
        if down, !presenter.isExpanded { expand() }
        if !down, presenter.isExpanded { collapse() }
    }

    private func startClickAway() {
        guard clickAway == nil else { return }
        clickAway = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIfAway() }
        }
    }

    private func stopClickAway() {
        if let clickAway { NSEvent.removeMonitor(clickAway) }
        clickAway = nil
    }

    private func watchMenus() {
        for (name, open) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            menuObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isMenuOpen = open
                    if !open, self.presenter.isExpanded { self.after(0.6) { [weak self] in self?.closeIfAway() } }
                }
            })
        }
    }

    // MARK: Drags

    /// A file is being dragged somewhere on this display. Opens the shelf when it comes near the camera.
    func dragNearby(at point: CGPoint) {
        guard screenFrame.contains(point) || point.y >= screenFrame.maxY - 1 else { return }
        let zone = CGRect(x: screenFrame.midX - 210, y: screenFrame.maxY - 76, width: 420, height: 80)
        if zone.contains(point) {
            guard !presenter.isExpanded else { return }
            presenter.tap()
            dragEntered(NSPasteboard(name: .drag))
            expand(.shelf)
            openedByDrag = true
        } else if openedByDrag, !islandOnScreen.insetBy(dx: -40, dy: -40).contains(point) {
            collapse()
        }
    }

    func dragReleased() {
        guard openedByDrag else { return }
        openedByDrag = false
        after(1.4) { [weak self] in self?.closeIfAway() }
    }

    /// Looks up the possible formats early, so they are there when the pointer arrives.
    func dragEntered(_ board: NSPasteboard) {
        guard model.prefs.shelf else { return }
        let extensions = Self.fileExtensions(on: board)
        presenter.dragExtensions = extensions
        Task { await model.shelf.converter.learn(extensions) }
    }

    /// Without duplicates; empty when there is something among them that isn't a file.
    private static func fileExtensions(on board: NSPasteboard) -> [String] {
        var found: [String] = []
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            found = urls.map(\.pathExtension)
        } else if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] {
            found = promises.flatMap(\.fileTypes).map { UTType($0)?.preferredFilenameExtension ?? $0 }
        }
        return NSOrderedSet(array: found.map { $0.lowercased() }).array as? [String] ?? []
    }

    func dragMoved(to point: CGPoint) {
        guard model.prefs.shelf else { return }
        pending?.cancel()
        if !presenter.isExpanded { expand(.shelf) }
        presenter.tab = .shelf
        presenter.isDropTargeted = true
        let zone = presenter.zone(at: point)
        guard zone != presenter.dropZone else { return }
        if zone != .shelf { presenter.tap() }
        presenter.dropZone = zone
    }

    func dragEnded() {
        presenter.isDropTargeted = false
        presenter.dropZone = .shelf
        after(1.2) { [weak self] in self?.closeIfAway() }
    }

    func dropped(_ info: NSDraggingInfo, at point: CGPoint) -> Bool {
        guard model.prefs.shelf else { return false }
        let board = info.draggingPasteboard, shelf = model.shelf, zone = presenter.zone(at: point)
        let accept: ([URL], Bool) -> Void = { urls, isPromised in
            if case .format(let target) = zone { return shelf.convert(urls, to: target, ownCopies: isPromised) }
            shelf.add(urls)
            if zone == .airDrop { shelf.airDrop(urls) }
        }
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            accept(urls, false)
            return true
        }
        // Photos, Mail and browsers hand over a promise and write the file afterwards.
        if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            let folder = if case .format = zone { ConvertService.temporaryFolder() } else { shelf.folder }
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                    if error == nil { MainActor.assumeIsolated { accept([url], true) } }
                }
            }
            return true
        }
        if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            shelf.addImage(png)
            return true
        }
        if let text = board.string(forType: .string) ?? board.string(forType: .URL), !text.isEmpty {
            shelf.addText(text)
            return true
        }
        return false
    }
}

/// One island per display, rebuilt when displays come and go.
@MainActor
final class IslandManager {
    private let model: AppModel
    private var islands: [CGDirectDisplayID: IslandController] = [:]
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var monitors: [Any] = []
    private var dragBaseline = NSPasteboard(name: .drag).changeCount

    init(model: AppModel) { self.model = model }

    func start() {
        rebuild()
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.rebuild() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observe(workspace, name) { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.checkFullScreen() }
            }
        }
        checkFullScreen()
        watchDrags()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(action) }))
    }

    func rebuild() {
        let screens = NSScreen.screens
        let wanted = model.prefs.allDisplays ? screens : [screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first].compactMap { $0 }
        let ids = Set(wanted.compactMap(\.displayID))
        for (id, island) in islands where !ids.contains(id) {
            island.tearDown()
            islands[id] = nil
        }
        for screen in wanted {
            guard let id = screen.displayID else { continue }
            if let island = islands[id] { island.update(screen: screen) } else { islands[id] = IslandController(screen: screen, model: model) }
        }
    }

    /// The island on the display with the pointer, or the only one there is.
    var current: IslandController? {
        let id = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }?.displayID
        return id.flatMap { islands[$0] } ?? islands.values.first
    }

    func collapseAll() { islands.values.forEach { $0.collapse() } }

    // MARK: Full screen

    /// Window bounds are readable without any permission. A normal-level window as wide as the display that
    /// reaches from the bottom up to the camera only exists in full screen.
    private func checkFullScreen() {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let frames = list.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0, let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        // A visible menu bar means a regular space, where a maximised window is just a big window.
        let menuBars = list.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        for (id, island) in islands {
            let display = CGDisplayBounds(id)
            let covered = frames.contains { $0.minX <= display.minX && $0.maxX >= display.maxX && $0.maxY >= display.maxY
                && $0.height >= display.height - island.presenter.metrics.height - 8 }
            let hasMenuBar = menuBars.contains { $0.minY == display.minY && $0.width >= display.width && display.intersects($0) }
            let full = covered && !hasMenuBar
            if island.presenter.isFullScreen != full { island.presenter.isFullScreen = full }
        }
    }

    // MARK: Drags anywhere on screen

    /// Global mouse monitors need no permission and only fire while a button is held, so idle cost is zero.
    private func watchDrags() {
        let board = NSPasteboard(name: .drag)
        let types: [NSPasteboard.PasteboardType] = [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { self?.dragBaseline = board.changeCount }
            },
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.prefs.shelf, board.changeCount != self.dragBaseline,
                          board.availableType(from: types) != nil else { return }
                    let point = NSEvent.mouseLocation
                    self.islands.values.forEach { $0.dragNearby(at: point) }
                }
            },
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                MainActor.assumeIsolated { self?.islands.values.forEach { $0.dragReleased() } }
            },
        ].compactMap { $0 }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}
