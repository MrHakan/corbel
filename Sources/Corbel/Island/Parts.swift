import CorbelCore
import SwiftUI

/// Text and fill levels on black. Nothing else in the app invents its own greys.
enum Ink {
    static let primary = Color.white.opacity(0.95)
    static let secondary = Color.white.opacity(0.60)
    static let tertiary = Color.white.opacity(0.40)
    static let fill = Color.white.opacity(0.07)
    static let fillHover = Color.white.opacity(0.13)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Ink.fill, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

struct Cover: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Ink.tertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}

struct IconButton: ButtonStyle {
    var size: CGFloat = 28
    var isOn = false
    var tint: Color = Ink.primary

    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, style: self) }

    private struct Look: View {
        let configuration: Configuration
        let style: IconButton
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(style.isOn || hovering ? style.tint : Ink.secondary)
                .frame(width: style.size, height: style.size)
                .background(style.isOn ? Ink.fillHover : hovering ? Ink.fill : .clear, in: .rect(cornerRadius: style.size * 0.32, style: .continuous))
                .contentShape(.rect)
                .opacity(isEnabled ? 1 : 0.35)
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

struct PillButton: ButtonStyle {
    var prominent = false
    var fills = false

    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, style: self) }

    private struct Look: View {
        let configuration: Configuration
        let style: PillButton
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(style.prominent ? Color.black : Ink.primary)
                .padding(.horizontal, 10)
                .frame(maxWidth: style.fills ? .infinity : nil)
                .frame(height: 26)
                .background(style.prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(hovering ? Ink.fillHover : Ink.fill), in: .capsule)
                .contentShape(.capsule)
                .opacity(isEnabled ? 1 : 0.35)
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

struct ProgressRing: View {
    var value: Double
    var width: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: value).stroke(.tint, style: .init(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.2), value: value)
    }
}

struct TimerText: View {
    let timer: Countdown

    var body: some View {
        if timer.isPaused {
            Text(Clock.countdown(timer.remaining(at: Date()))).monospacedDigit()
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Clock.countdown(timer.remaining(at: context.date))).monospacedDigit().contentTransition(.numericText(countsDown: true))
            }
        }
    }
}

struct TimerRing: View {
    let timer: Countdown
    let tint: Color
    var width: CGFloat = 4

    var body: some View {
        TimelineView(.periodic(from: .now, by: timer.isPaused ? 3600 : 1)) { context in
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: width)
                Circle().trim(from: 0, to: 1 - timer.progress(at: context.date))
                    .stroke(timer.isPaused ? Ink.secondary : tint, style: .init(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(width / 2)
        }
    }
}
