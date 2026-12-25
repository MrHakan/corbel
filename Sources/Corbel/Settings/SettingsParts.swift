import SwiftUI

/// White symbol on a colored square, the way macOS marks things that can be set.
struct Badge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [color.mix(.white, 0.16), color.mix(.black, 0.12)], startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: size * 0.28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}

extension Color {
    func mix(_ other: NSColor, _ part: CGFloat) -> Color { Color(nsColor: NSColor(self).usingColorSpace(.sRGB)?.blended(withFraction: part, of: other) ?? NSColor(self)) }
}

/// Symbol, name, a few words, and something at the end. Every line in the settings is one of these.
struct TileLabel<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var note = ""
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 11) {
            Badge(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
    }
}

/// A setting that is on or off. All of it is the switch.
struct ToggleTile: View {
    let symbol: String
    let color: Color
    let title: String
    var note = ""
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            TileLabel(symbol: symbol, color: color, title: title, note: note) { TintedSwitch(isOn: isOn) }
        }
        .buttonStyle(LiftButton())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.isEmpty ? title : "\(title). \(note)")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction { isOn.toggle() }
    }
}

private struct TintedSwitch: View {
    let isOn: Bool
    @Environment(\.accent) private var accent
    var body: some View { SwitchShape(isOn: isOn, tint: accent) }
}

private struct AccentKey: EnvironmentKey { static let defaultValue = Color.white }

extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

/// Something to press, with a word or a symbol at the end that says what happens.
struct ActionTile<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var note = ""
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button(action: action) { TileLabel(symbol: symbol, color: color, title: title, note: note) { trailing } }.buttonStyle(LiftButton())
    }
}

/// A few values to pick from, at the end of a tile.
struct Segments<Value: Hashable>: View {
    let label: String
    let choices: [(value: Value, title: String)]
    let selection: Value?
    let select: (Value) -> Void
    @State private var hovered: Value?
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let isOn = choice.value == selection
                Button { select(choice.value) } label: {
                    Text(choice.title).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(isOn ? .black : hovered == choice.value ? Ink.primary : Ink.secondary)
                        .frame(minWidth: 52, minHeight: 30)
                        .background(isOn ? accent : hovered == choice.value ? Ink.fillHover : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? choice.value : hovered == choice.value ? nil : hovered }
                .accessibilityLabel("\(label) \(choice.title)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.black.opacity(0.32), in: .capsule)
        .animation(.easeOut(duration: 0.14), value: selection)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

/// Two tiles side by side.
struct Tiles<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) { content } }
}

/// A choice shown as a picture instead of a word in a menu.
struct PictureChoice<Picture: View>: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture
    @Environment(\.accent) private var accent

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                picture.frame(maxWidth: .infinity).frame(height: 74).clipped()
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(isOn ? Ink.primary : Ink.secondary)
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isOn ? accent : Ink.tertiary)
                }
                .padding(.horizontal, 12).frame(height: 36)
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(accent, lineWidth: 1.5).opacity(isOn ? 0.9 : 0) }
        }
        .buttonStyle(LiftButton())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}

/// Something that needs the user before a feature can work, with the button that gets there.
struct Hint: View {
    let text: String
    var symbol = "exclamationmark.circle.fill"
    var color = Color.orange
    var button = ""
    var action: () -> Void = {}

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.system(size: 12)).foregroundStyle(Ink.primary)
            Spacer(minLength: 8)
            if !button.isEmpty { Button(button, action: action).buttonStyle(PillButton()) }
        }
        .padding(.leading, 14).padding(.trailing, 9)
        .frame(minHeight: 42)
        .background(color.opacity(0.10), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Ink.primary)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 26, minHeight: 25)
                    .background(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.11)], startPoint: .top, endPoint: .bottom),
                                in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.45), radius: 0, y: 1.5)
            }
        }
    }
}
