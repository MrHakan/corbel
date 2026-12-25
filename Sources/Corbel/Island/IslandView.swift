import CorbelCore
import SwiftUI

/// Black shape hanging off the top edge: outward curves at the top, round corners at the bottom.
/// With no flare it is a plain rounded rectangle, which is what floats on displays without a notch.
struct IslandShape: Shape {
    var flare: CGFloat
    var radius: CGFloat
    var floats: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { (flare, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2, rect.width / 2)
        if floats { return Path(roundedRect: rect, cornerRadius: r, style: .continuous) }
        let f = min(flare, max(0, rect.height - r))
        let left = rect.minX + f, right = rect.maxX - f
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: left, y: rect.minY), tangent2End: CGPoint(x: left, y: rect.maxY), radius: f)
        path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY), radius: r)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.minY), radius: r)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: f)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct IslandView: View {
    let model: AppModel
    @Bindable var presenter: IslandPresenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = presenter.layout
        let phase = presenter.phase
        let shape = IslandShape(flare: layout.flare, radius: layout.radius, floats: !presenter.metrics.hasNotch)
        let lifted = phase == .expanded || phase == .notice
        let spring: Animation = reduceMotion ? .easeOut(duration: 0.15)
            : .spring(response: phase == .expanded ? 0.40 : 0.34, dampingFraction: phase == .expanded ? 0.80 : 0.86)

        ZStack(alignment: .top) {
            content(phase)
                .padding(.horizontal, layout.flare)
                .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
                .background { surface(expanded: phase == .expanded) }
                .clipShape(shape)
                .overlay {
                    shape.stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(lifted ? 0.13 : 0)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
                .overlay {
                    if presenter.isDropTargeted { shape.stroke(model.accent.opacity(0.5), lineWidth: 1.5) }
                }
                .contentShape(shape)
                .shadow(color: .black.opacity(lifted ? 0.42 : 0), radius: 18, y: 8)
                .padding(.top, layout.offset)
                .onTapGesture { if phase != .expanded { openByClick() } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: layout)
        .animation(spring, value: presenter.isDropTargeted)
        .coordinateSpace(name: "canvas")
        .environment(\.colorScheme, .dark)
        .tint(model.accent)
    }

    @ViewBuilder private func surface(expanded: Bool) -> some View {
        if model.prefs.surface == .smoke, expanded {
            ZStack {
                Backdrop()
                // Solid beside the camera so the notch stays invisible, then clearing downwards.
                LinearGradient(stops: [.init(color: .black, location: 0.12), .init(color: .black.opacity(0.52), location: 0.6)],
                               startPoint: .top, endPoint: .bottom)
            }
        } else {
            Color.black
        }
    }

    @ViewBuilder private func content(_ phase: IslandPhase) -> some View {
        let quick = AnyTransition.opacity.animation(.easeOut(duration: 0.14))
        switch phase {
        case .idle:
            Color.clear
        case .compact(let wing):
            CompactView(model: model, metrics: presenter.metrics, wing: wing).transition(quick)
        case .level:
            if case .level(let level) = model.peek { LevelView(level: level, model: model).transition(quick) }
        case .notice:
            if case .notice(let notice) = model.peek {
                NoticeView(notice: notice, model: model, topInset: presenter.metrics.hasNotch ? presenter.metrics.height : 8).transition(quick)
            }
        case .expanded:
            ExpandedView(model: model, presenter: presenter)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(.easeOut(duration: 0.24).delay(0.05)),
                                        removal: .opacity.animation(.easeOut(duration: 0.1))))
        }
    }

    private func openByClick() {
        if case .notice(let notice) = model.peek, let link = notice.link {
            model.dismissPeek()
            NSWorkspace.shared.open(link)
            return
        }
        model.dismissPeek()
        NotificationCenter.default.post(name: .openIsland, object: presenter)
    }
}

extension Notification.Name {
    static let openIsland = Notification.Name("corbel.openIsland")
}

/// Live blur of whatever is behind the island.
struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
