import AppKit
import CorbelCore
import QuickLookThumbnailing
import SwiftUI

struct ShelfTab: View {
    @Bindable var shelf: ShelfStore
    @Bindable var presenter: IslandPresenter

    var body: some View {
        HStack(spacing: 10) {
            if presenter.isDropTargeted, !presenter.dragFormats.isEmpty {
                formats(presenter.dragFormats)
            } else {
                VStack(spacing: 8) {
                    if shelf.items.isEmpty { empty } else { files; actions }
                }
            }
            airDrop
        }
        .task(id: shelf.items) { await shelf.converter.learn(shelf.items.map(\.url.pathExtension)) }
    }

    // MARK: While dragging

    private func formats(_ formats: [String]) -> some View {
        HStack(spacing: 10) {
            DropTile(zone: .shelf, presenter: presenter, radius: 16) {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22, weight: .medium))
                    Text("Shelf").font(.system(size: 11.5, weight: .semibold))
                }
            }
            .frame(width: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text("Convert to").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.secondary).padding(.leading, 2)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(Array(stride(from: 0, to: formats.count, by: 4)), id: \.self) { start in
                        GridRow {
                            ForEach(start..<start + 4, id: \.self) { index in
                                if index < formats.count {
                                    DropTile(zone: .format(formats[index]), presenter: presenter, radius: 12) {
                                        Text(formats[index].uppercased()).font(.system(size: 14, weight: .semibold, design: .rounded))
                                    }
                                    .accessibilityLabel("Convert to \(formats[index])")
                                } else {
                                    Color.clear
                                }
                            }
                        }
                    }
                }
            }
        }
        .transition(.opacity.animation(.easeOut(duration: 0.12)))
    }

    // MARK: Contents

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 22, weight: .medium)).foregroundStyle(Ink.secondary)
            Text(presenter.isDropTargeted ? "Let go to keep it here" : "Drop files here").font(.system(size: 13, weight: .semibold))
            if shelf.converter.progress != nil || shelf.message != nil {
                status.frame(height: 26)
            } else {
                Text(shelf.converter.cli == nil ? "Text, links and images work too" : "Drag a file in to keep or convert it")
                    .font(.system(size: 11)).foregroundStyle(Ink.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(presenter.isDropTargeted && presenter.dropZone == .shelf ? 0.4 : 0.16), style: .init(lineWidth: 1.5, dash: [5, 5]))
        }
    }

    private var files: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 4) {
                ForEach(shelf.items) { item in
                    ShelfTile(item: item, shelf: shelf, close: presenter.close).transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: shelf.items)
        }
        .frame(maxHeight: .infinity)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            status
            Spacer(minLength: 4)
            Button("Convert") { convertMenu() }
            Button("Zip") { shelf.zip(shelf.targets) }
            if shelf.targets.contains(where: \.isImage) { Button("Shrink") { shelf.shrink(shelf.targets) }.help("Smaller JPEG copies, 2048 px") }
            Button("Copy") { shelf.copy(shelf.targets) }
            Button(shelf.selection.isEmpty ? "Clear" : "Remove") { shelf.remove(shelf.targets) }.help("Takes files off the shelf. The originals stay where they are.")
        }
        .buttonStyle(PillButton())
        .disabled(shelf.busy != nil)
    }

    private var status: some View {
        HStack(spacing: 6) {
            if let busy = shelf.busy {
                ProgressView().controlSize(.mini)
                Text(busy + "…")
            } else if let progress = shelf.converter.progress {
                ProgressRing(value: progress, width: 2).frame(width: 12, height: 12)
                Text("Converting \(Int(progress * 100))%")
                Button("Stop") { shelf.converter.stop() }.buttonStyle(PillButton())
            } else if case .installing(let fraction) = shelf.converter.engine {
                ProgressRing(value: fraction ?? 1, width: 2).frame(width: 12, height: 12)
                Text(fraction.map { "Getting Filee \(Int($0 * 100))%" } ?? "Setting up Filee…")
            } else {
                Text(shelf.message ?? caption)
            }
        }
        .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary).lineLimit(1)
    }

    private func convertMenu() {
        let targets = shelf.targets
        Task {
            await shelf.converter.learn(targets.map(\.url.pathExtension))
            let menu = NSMenu()
            menu.addFormats(for: targets, shelf: shelf)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    private var caption: String {
        let count = shelf.selection.isEmpty ? shelf.items.count : shelf.selection.count
        return "\(count) \(count == 1 ? "file" : "files")" + (shelf.selection.isEmpty ? "" : " selected")
    }

    private var isOnAirDrop: Bool { presenter.isDropTargeted && presenter.dropZone == .airDrop }

    private var airDrop: some View {
        Button { shelf.airDrop(shelf.targets.map(\.url)) } label: {
            VStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.up.forward").font(.system(size: 24, weight: .medium))
                    .symbolEffect(.variableColor.iterative, isActive: isOnAirDrop)
                Text("AirDrop").font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(isOnAirDrop ? .black : Ink.primary)
            .frame(width: 104)
            .frame(maxHeight: .infinity)
            .background(isOnAirDrop ? AnyShapeStyle(.tint) : AnyShapeStyle(Ink.fill), in: .rect(cornerRadius: 16, style: .continuous))
            .scaleEffect(isOnAirDrop ? 1.03 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isOnAirDrop)
        }
        .buttonStyle(.plain)
        .disabled(shelf.items.isEmpty && !presenter.isDropTargeted)
        .help("Drop here to AirDrop, or click to send what's on the shelf")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { presenter.zoneFrames[.airDrop] = $0 }
    }
}

/// A target for the file being dragged. The panel does the hit testing; this only reports where it is and lights up.
private struct DropTile<Label: View>: View {
    let zone: DropZone
    let presenter: IslandPresenter
    let radius: CGFloat
    @ViewBuilder var label: Label

    var body: some View {
        let isOn = presenter.dropZone == zone
        label
            .foregroundStyle(isOn ? .black : Ink.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Ink.fill), in: .rect(cornerRadius: radius, style: .continuous))
            .scaleEffect(isOn ? 1.03 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isOn)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { presenter.zoneFrames[zone] = $0 }
    }
}

struct ShelfTile: View {
    let item: ShelfItem
    let shelf: ShelfStore
    let close: () -> Void
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    private var isSelected: Bool { shelf.selection.contains(item.id) }

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: 60, height: 54)
                .clipShape(.rect(cornerRadius: 5, style: .continuous))
            Text(item.name).font(.system(size: 10.5)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? Ink.primary : Ink.secondary)
                .frame(height: 27, alignment: .top)
        }
        .padding(.top, 8)
        .padding(.horizontal, 6)
        .frame(width: 88)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(isSelected ? Ink.fillHover : hovering ? Ink.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay { TileMouse(item: item, shelf: shelf, close: close) }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { shelf.remove([item]) } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 16, height: 16).background(.white.opacity(0.85), in: .circle)
                }
                .buttonStyle(.plain).padding(4).accessibilityLabel("Remove \(item.name)")
            }
        }
        .onHover { hovering = $0 }
        .task(id: item.url) { thumbnail = await Self.thumbnail(item.url) }
        .help(item.name)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { shelf.toggle(item, extending: false) }
        .accessibilityAction(named: "Open") { NSWorkspace.shared.open(item.url) }
    }

    private static func thumbnail(_ url: URL) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 60, height: 54), scale: 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

/// Clicks, menus and drags for a tile. SwiftUI can only drag one item at a time; this drags the whole selection.
struct TileMouse: NSViewRepresentable {
    let item: ShelfItem
    let shelf: ShelfStore
    let close: () -> Void

    func makeNSView(context: Context) -> MouseView { MouseView() }
    func updateNSView(_ view: MouseView, context: Context) { (view.item, view.shelf, view.close) = (item, shelf, close) }

    final class MouseView: NSView {
        var item: ShelfItem?
        var shelf: ShelfStore?
        var close: () -> Void = {}
        private var isDragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { isDragging = false }

        override func mouseUp(with event: NSEvent) {
            guard !isDragging, let item, let shelf else { return }
            if event.clickCount == 2 { NSWorkspace.shared.open(item.url); return close() }
            shelf.toggle(item, extending: !event.modifierFlags.intersection([.command, .shift]).isEmpty)
        }

        override func mouseDragged(with event: NSEvent) {
            guard !isDragging, let item, let shelf else { return }
            isDragging = true
            let group = shelf.selection.contains(item.id) ? shelf.targets : [item]
            let start = convert(event.locationInWindow, from: nil)
            let items = group.enumerated().map { index, entry in
                let drag = NSDraggingItem(pasteboardWriter: entry.url as NSURL)
                let offset = CGFloat(min(index, 4)) * 5
                drag.setDraggingFrame(CGRect(x: start.x - 24 + offset, y: start.y - 24 - offset, width: 48, height: 48),
                                      contents: NSWorkspace.shared.icon(forFile: entry.url.path))
                return drag
            }
            ShelfDragSource.shared.onEnd = close
            beginDraggingSession(with: items, event: event, source: ShelfDragSource.shared)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let item, let shelf else { return nil }
            if !shelf.selection.contains(item.id) { shelf.selection = [item.id] }
            let group = shelf.targets
            let menu = NSMenu()
            menu.addAction("Open") { group.forEach { NSWorkspace.shared.open($0.url) } }
            menu.addAction("Show in Finder") { shelf.reveal(group) }
            menu.addAction("AirDrop…") { shelf.airDrop(group.map(\.url)) }
            menu.addItem(.separator())
            menu.addAction("Copy") { shelf.copy(group) }
            menu.addAction("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(group.map(\.url.path).joined(separator: "\n"), forType: .string)
            }
            let convert = NSMenuItem(title: "Convert to", action: nil, keyEquivalent: "")
            convert.submenu = NSMenu()
            convert.submenu?.addFormats(for: group, shelf: shelf)
            menu.addItem(convert)
            menu.addAction("Zip") { shelf.zip(group) }
            if group.contains(where: \.isImage) { menu.addAction("Shrink Images") { shelf.shrink(group) } }
            if group.count == 1, item.isImage { menu.addAction("Copy Text from Image") { shelf.copyText(from: item) } }
            menu.addItem(.separator())
            menu.addAction("Remove from Shelf") { shelf.remove(group) }
            return menu
        }
    }
}

/// Outlives the tile, which disappears while the island closes under the drag.
final class ShelfDragSource: NSObject, NSDraggingSource {
    static let shared = ShelfDragSource()
    var onEnd: () -> Void = {}

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { onEnd() }
}

private final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}

extension NSMenu {
    /// The usual formats first, the rest in a submenu, or the way to get Filee when it isn't there.
    @MainActor func addFormats(for items: [ShelfItem], shelf: ShelfStore) {
        let converter = shelf.converter
        let note = { (text: String) in self.addItem(NSMenuItem(title: text, action: nil, keyEquivalent: "")) }
        switch converter.engine {
        case .ready: break
        case .installing: return note("Getting Filee…")
        case .missing, .failed:
            note("Converting uses Filee, a free program that runs on your Mac")
            addAction("Get Filee (\(ConvertService.downloadSize))") { Task { await converter.install() } }
            return
        }
        let extensions = NSOrderedSet(array: items.map { $0.url.pathExtension.lowercased() }).array as? [String] ?? []
        let urls = items.map(\.url), usual = converter.suggestions(for: extensions, limit: 9)
        guard !usual.isEmpty else { return note(items.count == 1 ? "No formats for this file" : "No format fits all of these files") }
        for format in usual { addAction(format.uppercased()) { shelf.convert(urls, to: format) } }
        let rest = converter.targets(for: extensions).filter { !usual.contains($0) }.sorted()
        guard !rest.isEmpty else { return }
        addItem(.separator())
        let more = NSMenuItem(title: "More Formats", action: nil, keyEquivalent: "")
        more.submenu = NSMenu()
        for format in rest { more.submenu?.addAction(format.uppercased()) { shelf.convert(urls, to: format) } }
        addItem(more)
    }

    /// Closure-based item; the item keeps its handler alive.
    @discardableResult
    func addAction(_ title: String, key: String = "", _ run: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: key)
        item.target = action
        item.representedObject = action
        addItem(item)
        return item
    }
}
