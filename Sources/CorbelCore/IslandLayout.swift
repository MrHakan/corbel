import CoreGraphics

/// The camera housing of one display, or the lack of it.
public struct NotchMetrics: Equatable, Sendable {
    public var width: CGFloat
    public var height: CGFloat
    public var hasNotch: Bool

    public init(width: CGFloat, height: CGFloat, hasNotch: Bool) {
        self.width = width
        self.height = height
        self.hasNotch = hasNotch
    }

    /// `left` and `right` are the menu bar areas beside the camera (NSScreen.auxiliaryTop…Area).
    public static func measure(screenWidth: CGFloat, safeTop: CGFloat, left: CGRect?, right: CGRect?,
                               menuBarHeight: CGFloat) -> NotchMetrics {
        guard safeTop > 0, let left, let right, right.minX > left.maxX else {
            return NotchMetrics(width: 180, height: max(24, menuBarHeight), hasNotch: false)
        }
        return NotchMetrics(width: even(right.minX - left.maxX), height: safeTop, hasNotch: true)
    }

    /// There are no pixels behind the camera, so a pointer in there is invisible. Returns the nearest spot below it,
    /// in the same coordinates as `screen` (origin bottom left), or nil when the pointer can be seen.
    public func wayOut(from point: CGPoint, screen: CGRect) -> CGPoint? {
        guard hasNotch, abs(point.x - screen.midX) < width / 2, point.y > screen.maxY - height, point.y <= screen.maxY + 1 else { return nil }
        return CGPoint(x: point.x, y: screen.maxY - height)
    }

    static func even(_ value: CGFloat) -> CGFloat { (value / 2).rounded(.up) * 2 }
}

/// The same in the coordinates the pointer is moved in: origin at the top left of the primary display, y pointing down.
public struct CameraEdge: Equatable, Sendable {
    public var metrics: NotchMetrics
    public var screen: CGRect
    /// `maxY` of the primary display.
    public var primaryTop: CGFloat

    public init(metrics: NotchMetrics, screen: CGRect, primaryTop: CGFloat) {
        self.metrics = metrics
        self.screen = screen
        self.primaryTop = primaryTop
    }

    public func wayOut(from point: CGPoint) -> CGPoint? {
        metrics.wayOut(from: flip(point), screen: screen).map(flip)
    }

    /// Whether the pointer, with its origin at the bottom left, could be behind the camera a moment from now.
    public func isNear(_ point: CGPoint) -> Bool {
        metrics.hasNotch && abs(point.x - screen.midX) < metrics.width / 2 + 60 && point.y > screen.maxY - metrics.height - 60
    }

    private func flip(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: primaryTop - point.y) }
}

public enum IslandPhase: Equatable, Sendable {
    /// Nothing to say: exactly the notch, or a hairline handle on displays without one.
    case idle
    /// Live activity beside the camera; `wing` is the room on each side.
    case compact(wing: CGFloat)
    /// Volume or brightness.
    case level
    /// One line of text under the camera.
    case notice
    case expanded
}

public struct IslandLayout: Equatable, Sendable {
    public var size: CGSize
    /// Radius of the outward curve where the island meets the screen edge.
    public var flare: CGFloat
    public var radius: CGFloat
    /// Distance from the top of the screen.
    public var offset: CGFloat

    public static let expandedWidth: CGFloat = 640
    public static let expandedBody: CGFloat = 172

    public init(phase: IslandPhase, metrics: NotchMetrics, hovering: Bool = false) {
        let notch = metrics.hasNotch
        let top = metrics.height
        switch phase {
        case .idle:
            if notch {
                let grow: CGFloat = hovering ? 10 : 0
                size = CGSize(width: metrics.width + grow * 2, height: top + grow / 2)
                flare = hovering ? 5 : 0
                radius = 10
                offset = 0
            } else {
                size = hovering ? CGSize(width: 150, height: 14) : CGSize(width: 110, height: 6)
                flare = 0
                radius = size.height / 2
                offset = 3
            }
        case .compact(let wing):
            let grow: CGFloat = hovering ? 4 : 0
            size = CGSize(width: (notch ? metrics.width : 64) + (wing + grow) * 2, height: top + (notch ? grow : 0))
            flare = notch ? 6 : 0
            radius = notch ? 12 : size.height / 2
            offset = notch ? 0 : 3
        case .level:
            size = CGSize(width: (notch ? metrics.width : 64) + 104 * 2, height: top)
            flare = notch ? 6 : 0
            radius = notch ? 12 : size.height / 2
            offset = notch ? 0 : 3
        case .notice:
            size = CGSize(width: max(metrics.width + 150, 360), height: (notch ? top : 8) + 56)
            flare = notch ? 8 : 0
            radius = 24
            offset = notch ? 0 : 6
        case .expanded:
            size = CGSize(width: Self.expandedWidth, height: max(top, 32) + Self.expandedBody)
            flare = notch ? 12 : 0
            radius = 30
            offset = notch ? 0 : 6
        }
        size.width = NotchMetrics.even(size.width)
    }
}
