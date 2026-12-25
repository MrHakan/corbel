import AppKit
import CorbelCore
import Observation

/// Where a dragged file would land.
enum DropZone: Hashable {
    case shelf, airDrop
    case format(String)
}

/// One island's state on one display.
@MainActor @Observable
final class IslandPresenter {
    @ObservationIgnored let model: AppModel
    var metrics: NotchMetrics
    var tab: Tab = .home
    var isExpanded = false
    /// The open island is built but invisible, ready to appear without a hitch.
    var isPrepared = false
    /// Drawn inside the settings window instead of on the screen.
    @ObservationIgnored var isPreview = false
    var isHovering = false
    var isDropTargeted = false
    var dropZone = DropZone.shelf
    /// File types of the current drag; decides which formats are offered.
    var dragExtensions: [String] = []
    var isFullScreen = false
    /// Bumped when the clipboard is opened by shortcut, so its search field takes the keyboard.
    var focusSearch = 0
    @ObservationIgnored var zoneFrames: [DropZone: CGRect] = [:]
    @ObservationIgnored var close: () -> Void = {}

    init(model: AppModel, metrics: NotchMetrics) {
        self.model = model
        self.metrics = metrics
    }

    var dragFormats: [String] { model.shelf.converter.suggestions(for: dragExtensions) }

    /// Frames of tiles that are gone stay in the list, so only what is on screen right now counts.
    func zone(at point: CGPoint) -> DropZone {
        let shown = [DropZone.airDrop] + dragFormats.map(DropZone.format)
        return shown.first { zoneFrames[$0]?.contains(point) ?? false } ?? .shelf
    }

    var phase: IslandPhase {
        if isExpanded { return .expanded }
        switch model.peek {
        case .level: return .level
        case .notice: return .notice
        case nil: break
        }
        if isFullScreen, model.prefs.quietInFullScreen { return .idle }
        if model.shelf.converter.progress != nil || model.timer != nil { return .compact(wing: 58) }
        if model.showsMusic { return .compact(wing: 38) }
        return .idle
    }

    var layout: IslandLayout { IslandLayout(phase: phase, metrics: metrics, hovering: isHovering) }

    func tap() { if model.prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
}
