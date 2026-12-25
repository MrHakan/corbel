import CorbelCore
import SwiftUI

/// What the island in the settings window is showing.
enum PreviewScene: Hashable {
    case closed, home, today, shelf, convert, clipboard, tools
    case song, volume, battery, output, eyes
}

/// The real island with sample data, following the settings as they change.
@MainActor @Observable
final class IslandPreview {
    let model = Demo.model()
    let presenter: IslandPresenter

    init() {
        presenter = IslandPresenter(model: model, metrics: NotchMetrics(width: 186, height: 32, hasNotch: true))
        presenter.isPreview = true
        presenter.isPrepared = true
    }

    func follow(_ prefs: Prefs) {
        let demo = model.prefs
        (demo.surface, demo.accent, demo.coverTint) = (prefs.surface, prefs.accent, prefs.coverTint)
        (demo.shelf, demo.clipboard) = (prefs.shelf, prefs.clipboard)
        model.calendar.preview(prefs.calendar ? [Demo.event] : [])
        if prefs.weather {
            var weather = Demo.weather
            if prefs.fahrenheit { (weather.temperature, weather.high, weather.low) = (65, 70, 55) }
            model.weather.preview(weather, place: prefs.place ?? Demo.place)
        } else {
            model.weather.stop()
        }
    }

    func show(_ scene: PreviewScene, prefs: Prefs) {
        let tint = model.accent
        model.prefs.music = scene != .today && prefs.music
        (presenter.isDropTargeted, presenter.dragExtensions, presenter.dropZone) = (scene == .convert, ["heic"], .format("jpg"))
        let tab: Tab? = switch scene {
        case .home, .today: .home
        case .shelf, .convert: .shelf
        case .clipboard: .clipboard
        case .tools: .tools
        default: nil
        }
        if let tab { presenter.tab = tab }
        presenter.isExpanded = tab != nil
        model.peek = switch scene {
        case .song: .notice(Notice(symbol: "music.note", title: "Slow Light", detail: "Northern Rooms", artwork: model.media.artwork))
        case .volume: .level(Level(kind: .volume, value: 0.62))
        case .battery: .notice(Notice(symbol: "bolt.fill", tint: .green, title: "Power connected", detail: "82%"))
        case .output: .notice(Notice(symbol: "headphones", title: "Headphones", detail: "Audio output"))
        case .eyes: .notice(Notice(symbol: "eye", tint: tint, title: "Look into the distance", detail: "20 seconds for your eyes",
                                   countdownTo: Date().addingTimeInterval(20)))
        default: nil
        }
    }
}

/// A piece of a screen with the island on it.
struct Stage: View {
    static let height: CGFloat = 218

    let preview: IslandPreview
    let prefs: Prefs
    @Binding var scene: PreviewScene
    var choices: [(title: String, scene: PreviewScene)] = []
    var isOff = false
    /// Lets the pointer open the island right here, the way it is set to open.
    var isLive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOpen: Bool { preview.presenter.isExpanded }

    var body: some View {
        // Small states are drawn larger, so they are still something to look at.
        let scale: CGFloat = isOpen ? 0.88 : 1.2
        ZStack(alignment: .top) {
            Wallpaper()
            IslandView(model: preview.model, presenter: preview.presenter)
                .frame(width: 760, height: 320)
                .scaleEffect(scale, anchor: .top)
                .frame(width: 0, height: 0, alignment: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: scale)
            if isLive { hotZone }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .saturation(isOff ? 0 : 1)
        .opacity(isOff ? 0.4 : 1)
        .overlay(alignment: .bottom) { if choices.count > 1 { picker } }
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10)) }
        .animation(.easeOut(duration: 0.2), value: isOff)
        .onChange(of: scene, initial: true) { preview.show(scene, prefs: prefs) }
        .task(id: scene) {
            // Someone turning the volume up and down.
            guard scene == .volume, !reduceMotion else { return }
            for value in [0.62, 0.7, 0.78, 0.86, 0.78, 0.7, 0.62, 0.54, 0.46, 0.38, 0.46, 0.54].cycled(100) {
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                preview.model.peek = .level(Level(kind: .volume, value: value))
            }
        }
    }

    private var hotZone: some View {
        let size = isOpen ? CGSize(width: 564, height: 184) : CGSize(width: 340, height: 62)
        return Color.clear.contentShape(.rect)
            .frame(width: size.width, height: size.height)
            .onHover { inside in
                if !inside { scene = .closed } else if prefs.openGesture == .hover { scene = .home }
            }
            .onTapGesture { scene = isOpen ? .closed : .home }
            .accessibilityHidden(true)
    }

    private var picker: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.scene) { choice in
                let isOn = choice.scene == scene
                Button { scene = choice.scene } label: {
                    Text(choice.title).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOn ? .black : .white.opacity(0.85))
                        .padding(.horizontal, 11).frame(height: 22)
                        .background(isOn ? .white : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.black.opacity(0.42), in: .capsule)
        .padding(.bottom, 9)
        .animation(.easeOut(duration: 0.16), value: scene)
    }
}

private extension Array {
    func cycled(_ times: Int) -> [Element] { (0..<times).flatMap { _ in self } }
}

/// Dusk in soft shapes, so black and glass both have something to stand out against.
struct Wallpaper: View {
    var body: some View {
        GeometryReader { box in
            let size = box.size
            ZStack {
                LinearGradient(colors: [Color(red: 0.24, green: 0.28, blue: 0.42), Color(red: 0.47, green: 0.44, blue: 0.60), Color(red: 0.84, green: 0.62, blue: 0.56)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                glow(Color(red: 0.36, green: 0.53, blue: 0.80), x: 0.12, y: 0.95, size)
                glow(Color(red: 0.97, green: 0.76, blue: 0.60), x: 0.92, y: 1.0, size)
                glow(Color(red: 0.55, green: 0.42, blue: 0.70), x: 0.62, y: 0.25, size)
            }
        }
        .clipped()
    }

    private func glow(_ color: Color, x: CGFloat, y: CGFloat, _ size: CGSize) -> some View {
        RadialGradient(colors: [color.opacity(0.8), color.opacity(0)], center: UnitPoint(x: x, y: y), startRadius: 0, endRadius: size.width * 0.42)
    }
}
