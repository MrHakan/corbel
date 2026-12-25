import CorbelCore
import SwiftUI

/// Live activity beside the camera: cover on the left, motion or time on the right.
struct CompactView: View {
    let model: AppModel
    let metrics: NotchMetrics
    let wing: CGFloat

    private var converting: Double? { model.shelf.converter.progress }

    private var label: String {
        if let converting { return "Converting, \(Int(converting * 100)) percent" }
        return model.media.song.map { "Playing \($0.title), \($0.artist)" } ?? "Timer running"
    }

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if converting != nil {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                } else if model.showsMusic {
                    Cover(image: model.media.artwork, size: 20, radius: 5)
                } else if let timer = model.timer {
                    TimerRing(timer: timer, tint: model.accent, width: 2.5).frame(width: 16, height: 16)
                }
            }
            .frame(width: wing)
            Spacer(minLength: 0)
            Group {
                if let converting {
                    HStack(spacing: 5) {
                        ProgressRing(value: converting, width: 2).frame(width: 12, height: 12)
                        Text("\(Int(converting * 100))%").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                } else if let timer = model.timer {
                    TimerText(timer: timer)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(timer.isPaused ? Ink.secondary : model.accent)
                } else {
                    PlayingBars(isPlaying: model.media.song?.isPlaying ?? false, color: model.mediaTint).frame(width: 18, height: 13)
                }
            }
            .frame(width: wing)
        }
        .frame(height: metrics.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

struct LevelView: View {
    let level: Level
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: level.symbol)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24)
                .padding(.leading, 16)
            Spacer(minLength: 0)
            Meter(value: level.isMuted ? 0 : level.value, tint: .white).frame(width: 70, height: 5).padding(.trailing, 18)
        }
        .foregroundStyle(level.isMuted ? Ink.secondary : Ink.primary)
        .frame(maxHeight: .infinity)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.kind == .volume ? "Volume" : "Brightness")
        .accessibilityValue("\(Int((level.value * 100).rounded())) percent")
    }
}

struct Meter: View {
    var value: Double
    var tint: Color

    var body: some View {
        GeometryReader { box in
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(tint).frame(width: value <= 0 ? 0 : max(box.size.height, box.size.width * min(1, value)))
        }
    }
}

struct NoticeView: View {
    let notice: Notice
    let model: AppModel
    let topInset: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            if let artwork = notice.artwork {
                Cover(image: artwork, size: 36, radius: 8)
            } else {
                ZStack {
                    Circle().fill(notice.tint.opacity(0.16))
                    if let end = notice.countdownTo {
                        TimelineView(.periodic(from: .now, by: 0.25)) { context in
                            let left = max(0, end.timeIntervalSince(context.date))
                            Circle().trim(from: 0, to: left / 20).stroke(notice.tint, style: .init(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90)).padding(1.5)
                            Text("\(Int(left.rounded(.up)))").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                        }
                    } else {
                        Image(systemName: notice.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(notice.tint)
                    }
                }
                .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                if !notice.detail.isEmpty { Text(notice.detail).font(.system(size: 11.5)).foregroundStyle(Ink.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if notice.link != nil {
                Button(notice.linkTitle) { model.dismissPeek(); notice.follow() }.buttonStyle(PillButton(prominent: true))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .padding(.top, topInset)
        .accessibilityElement(children: .combine)
    }
}

/// Four bars animated by Core Animation in the render server, so music costs the app no CPU.
struct PlayingBars: NSViewRepresentable {
    var isPlaying: Bool
    var color: Color

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) {
        view.color = NSColor(color).cgColor
        view.isPlaying = isPlaying
    }

    final class BarsView: NSView {
        private let bars = (0..<4).map { _ in CALayer() }
        private static let rest: [CGFloat] = [0.45, 0.85, 0.6, 0.35]
        var color: CGColor = .white { didSet { bars.forEach { $0.backgroundColor = color } } }
        var isPlaying = false { didSet { if isPlaying != oldValue { animate() } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            bars.forEach { layer?.addSublayer($0) }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let width: CGFloat = 2.6, gap = (bounds.width - width * 4) / 3
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height * (isPlaying ? Self.rest[i] : 0.24))
                bar.position = CGPoint(x: width / 2 + CGFloat(i) * (width + gap), y: bounds.midY)
                bar.cornerRadius = width / 2
            }
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            animate()
        }

        private func animate() {
            needsLayout = true
            for (i, bar) in bars.enumerated() {
                bar.removeAllAnimations()
                guard isPlaying, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                let motion = CAKeyframeAnimation(keyPath: "bounds.size.height")
                let steps: [[CGFloat]] = [[0.3, 0.8, 0.45, 0.95, 0.3], [0.9, 0.4, 1.0, 0.55, 0.9], [0.5, 1.0, 0.35, 0.75, 0.5], [0.35, 0.6, 0.9, 0.3, 0.35]]
                motion.values = steps[i].map { $0 * max(bounds.height, 13) }
                motion.duration = [1.05, 0.9, 1.2, 0.98][i]
                motion.calculationMode = .cubic
                motion.repeatCount = .infinity
                bar.add(motion, forKey: "dance")
            }
        }
    }
}
