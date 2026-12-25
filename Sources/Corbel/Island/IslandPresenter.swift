import AppKit
import CorbelCore
import Observation

/// One island's state on one display.
@MainActor @Observable
final class IslandPresenter {
    @ObservationIgnored let model: AppModel
    var metrics: NotchMetrics
    var tab: Tab = .home
    var isExpanded = false
    var isHovering = false
    var isDropTargeted = false
    var isAirDropTargeted = false
    var isFullScreen = false
    /// Bumped when the clipboard is opened by shortcut, so its search field takes the keyboard.
    var focusSearch = 0
    @ObservationIgnored var airDropFrame = CGRect.zero
    @ObservationIgnored var close: () -> Void = {}

    init(model: AppModel, metrics: NotchMetrics) {
        self.model = model
        self.metrics = metrics
    }

    var phase: IslandPhase {
        if isExpanded { return .expanded }
        switch model.peek {
        case .level: return .level
        case .notice: return .notice
        case nil: break
        }
        if isFullScreen, model.prefs.quietInFullScreen { return .idle }
        if model.timer != nil { return .compact(wing: 58) }
        if model.showsMusic { return .compact(wing: 38) }
        return .idle
    }

    var layout: IslandLayout { IslandLayout(phase: phase, metrics: metrics, hovering: isHovering) }

    func tap() { if model.prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
}
