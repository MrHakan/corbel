import AppKit
import CorbelCore
import SwiftUI

/// A borderless panel above the menu bar that never activates the app or steals the keyboard by itself.
final class IslandPanel: NSPanel {
    var mayBecomeKey = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        title = "Corbel"
    }

    override var canBecomeKey: Bool { mayBecomeKey }
    override var canBecomeMain: Bool { false }
    // AppKit would otherwise push the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
protocol IslandHostDelegate: AnyObject {
    func pointerEntered()
    func pointerExited()
    func pointerMoved()
    func swiped(down: Bool)
    func dragEntered(_ board: NSPasteboard)
    func dragMoved(to point: CGPoint)
    func dragEnded()
    func dropped(_ info: NSDraggingInfo, at point: CGPoint) -> Bool
}

/// Holds the SwiftUI island at a constant size, so resizing the window never moves or re-lays out the content.
/// Handles what SwiftUI is unreliable at in background panels: tracking and file drops (promises included).
final class IslandHostView: NSView {
    static let canvas = CGSize(width: 760, height: 320)

    weak var delegate: IslandHostDelegate?
    /// The island with the strip above a floating one, so the pointer can rest at the very top of the screen.
    var islandSize = CGSize.zero { didSet { if islandSize != oldValue { updateTrackingAreas() } } }
    /// Where that is in this view (origin bottom left). Derived, because the window changes its size first: a stored
    /// rectangle would be off for a moment, and the pointer would seem to leave and come back.
    var islandRect: CGRect {
        CGRect(x: (bounds.width - islandSize.width) / 2, y: bounds.height - islandSize.height, width: islandSize.width, height: islandSize.height)
    }

    private let hosting: NSView
    private var tracking: NSTrackingArea?
    private var isInside = false

    init(content: some View) {
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        self.hosting = hosting
        super.init(frame: .zero)
        addSubview(hosting)
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff]
            + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        hosting.frame = CGRect(x: (newSize.width - Self.canvas.width) / 2, y: newSize.height - Self.canvas.height,
                               width: Self.canvas.width, height: Self.canvas.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        islandRect.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if tracking?.rect != islandRect {
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: islandRect, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self)
            addTrackingArea(area)
            tracking = area
        }
        // The island can grow or shrink under a pointer that doesn't move.
        if let window { setInside(islandRect.touches(convert(window.mouseLocationOutsideOfEventStream, from: nil))) }
    }

    // AppKit also reports pointers resting a little below the island. Believing it would open the island, find the pointer
    // outside, close it and hear the same again, for as long as the pointer rests there. So the position decides.
    override func mouseEntered(with event: NSEvent) { if isOver(event) { setInside(true) } }
    override func mouseExited(with event: NSEvent) { setInside(false) }
    override func mouseMoved(with event: NSEvent) {
        if isOver(event) { setInside(true) }
        delegate?.pointerMoved()
    }

    private func isOver(_ event: NSEvent) -> Bool { islandRect.touches(convert(event.locationInWindow, from: nil)) }

    /// The same pointer is reported again for every new tracking area, so while the island grows it "enters" several times.
    private func setInside(_ inside: Bool) {
        guard inside != isInside else { return }
        isInside = inside
        inside ? delegate?.pointerEntered() : delegate?.pointerExited()
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.phase == .changed, abs(event.scrollingDeltaY) > 6, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return }
        let natural = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        delegate?.swiped(down: natural > 0)
    }

    // MARK: Drops

    /// In the coordinates SwiftUI measures the drop zones in: from the top left of the canvas.
    private func position(of info: NSDraggingInfo) -> CGPoint {
        let point = hosting.convert(info.draggingLocation, from: nil)
        return CGPoint(x: point.x, y: hosting.isFlipped ? point.y : hosting.bounds.height - point.y)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !(sender.draggingSource is ShelfDragSource) { delegate?.dragEntered(sender.draggingPasteboard) }
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Files dragged off the shelf and back again are already here.
        guard !(sender.draggingSource is ShelfDragSource) else { return [] }
        delegate?.dragMoved(to: position(of: sender))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { delegate?.dragEnded() }
    override func draggingEnded(_ sender: NSDraggingInfo) { delegate?.dragEnded() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        delegate?.dropped(sender, at: position(of: sender)) ?? false
    }
}

private extension CGRect {
    /// Like `contains`, but the topmost line counts as well: that is where a pointer pushed against the screen edge rests.
    func touches(_ point: CGPoint) -> Bool { contains(CGPoint(x: point.x, y: min(point.y, maxY - 0.5))) }
}
