import CorbelCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, look, music, shelf, clipboard, today, tools, alerts, awake, battery, shortcuts, about
    var id: String { rawValue }

    static let groups: [(title: String, pages: [SettingsPage])] = [
        ("", [.general, .look]),
        ("In the island", [.music, .shelf, .clipboard, .today, .tools]),
        ("Beside the camera", [.alerts]),
        ("Your Mac", [.awake, .battery]),
        ("Help", [.shortcuts, .about]),
    ]

    var title: String {
        switch self {
        case .look: "Appearance"
        case .alerts: "Volume & power"
        case .awake: "Keep awake"
        default: rawValue.capitalized
        }
    }

    var summary: String {
        switch self {
        case .general: "How the island opens and where it lives"
        case .look: "Surface and color"
        case .music: "Whatever is playing, in any app"
        case .shelf: "Park files, then drag them where you need them"
        case .clipboard: "Everything you copied, one click away"
        case .today: "Your next event and the weather"
        case .tools: "Focus timer and eye breaks"
        case .alerts: "Short notes beside the camera"
        case .awake: "For an hour, until your agents are done, or with the lid closed"
        case .battery: "Charge less, keep it cool, and it lasts longer"
        case .shortcuts: "Point at one to see what it opens"
        case .about: ""
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .look: "paintbrush.pointed.fill"
        case .music: "music.note"
        case .shelf: "tray.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .today: "calendar"
        case .tools: "timer"
        case .alerts: "speaker.wave.2.fill"
        case .awake: "cup.and.saucer.fill"
        case .battery: "battery.100percent.bolt"
        case .shortcuts: "command"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .general: Color(red: 0.45, green: 0.47, blue: 0.52)
        case .look: Color(red: 0.42, green: 0.40, blue: 0.88)
        case .music: Color(red: 0.93, green: 0.30, blue: 0.45)
        case .shelf: Color(red: 0.20, green: 0.52, blue: 0.95)
        case .clipboard: Color(red: 0.95, green: 0.56, blue: 0.18)
        case .today: Color(red: 0.90, green: 0.32, blue: 0.28)
        case .tools: Color(red: 0.60, green: 0.36, blue: 0.85)
        case .alerts: Color(red: 0.12, green: 0.62, blue: 0.62)
        case .awake: Color(red: 0.64, green: 0.45, blue: 0.30)
        case .battery: Color(red: 0.22, green: 0.66, blue: 0.36)
        case .shortcuts: Color(red: 0.36, green: 0.38, blue: 0.43)
        case .about: Color(red: 0.36, green: 0.38, blue: 0.43)
        }
    }
}

struct SettingsView: View {
    static let size = CGSize(width: 880, height: 640)

    let model: AppModel
    @State var page = SettingsPage.general
    @State private var preview = IslandPreview()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
            ScrollView {
                content.padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(red: 0.075, green: 0.078, blue: 0.088))
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .environment(\.accent, model.accent)
        .tint(model.accent)
        .onChange(of: look, initial: true) { preview.follow(model.prefs) }
    }

    /// Everything the preview copies from the real settings.
    private var look: [AnyHashable] {
        let prefs = model.prefs
        return [prefs.surface, prefs.accent, prefs.coverTint, prefs.shelf, prefs.clipboard, prefs.calendar, prefs.weather, prefs.fahrenheit, prefs.place?.id]
    }

    @ViewBuilder private var content: some View {
        let prefs = model.prefs
        switch page {
        case .general: GeneralPage(prefs: prefs, preview: preview)
        case .look: LookPage(prefs: prefs, preview: preview)
        case .music: MusicPage(model: model, prefs: prefs, preview: preview)
        case .shelf: ShelfPage(prefs: prefs, preview: preview, converter: model.shelf.converter)
        case .clipboard: ClipboardPage(model: model, prefs: prefs, preview: preview)
        case .today: TodayPage(model: model, prefs: prefs, preview: preview)
        case .tools: ToolsPage(model: model, prefs: prefs, preview: preview)
        case .alerts: AlertsPage(prefs: prefs, preview: preview)
        case .awake: AwakePage(model: model, prefs: prefs)
        case .battery: BatteryPage(model: model, prefs: prefs)
        case .shortcuts: ShortcutsPage(prefs: prefs, preview: preview)
        case .about: AboutPage()
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPage.groups, id: \.title) { group in
                if !group.title.isEmpty {
                    Text(group.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary)
                        .padding(.leading, 9).padding(.top, 14).padding(.bottom, 3)
                }
                ForEach(group.pages) { item in
                    SidebarItem(page: item, isSelected: page == item, isOff: isOff(item)) { page = item }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 50)
        .padding(.bottom, 14)
        .frame(width: 212)
        .frame(maxHeight: .infinity)
        .background(.white.opacity(0.035))
    }

    private func isOff(_ page: SettingsPage) -> Bool {
        let prefs = model.prefs
        return switch page {
        case .music: !prefs.music
        case .shelf: !prefs.shelf
        case .clipboard: !prefs.clipboard
        case .today: !prefs.calendar && !prefs.weather
        case .alerts: !prefs.volumeHUD && !prefs.powerNotices && !prefs.deviceNotices
        default: false
        }
    }
}

private struct SidebarItem: View {
    let page: SettingsPage
    let isSelected: Bool
    let isOff: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 9) {
                Badge(symbol: page.symbol, color: page.color, size: 22).saturation(isOff ? 0 : 1).opacity(isOff ? 0.6 : 1)
                Text(page.title).font(.system(size: 13, weight: isSelected ? .semibold : .medium)).foregroundStyle(isSelected ? Ink.primary : .white.opacity(0.78))
                Spacer(minLength: 0)
                if isOff { Text("Off").font(.system(size: 11)).foregroundStyle(Ink.tertiary) }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background(isSelected ? Ink.fillHover : hovering ? Ink.fill : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(isOff ? "Off" : "")
    }
}
