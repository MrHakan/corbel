import CorbelCore
import ServiceManagement
import SwiftUI

/// Title on top, picture below, then what can be changed. With `isOn` the title is the switch for the whole feature.
private struct PageLayout<Content: View>: View {
    let page: SettingsPage
    let stage: Stage?
    var isOn: Binding<Bool>?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let stage { stage }
            Group { content }
                .disabled(isOn?.wrappedValue == false)
                .opacity(isOn?.wrappedValue == false ? 0.4 : 1)
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(page.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.primary)
            Text(page.summary).font(.system(size: 12.5)).foregroundStyle(Ink.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var header: some View {
        if let isOn {
            HStack { title; MasterSwitch(title: page.title, isOn: isOn) }
        } else {
            title
        }
    }
}

private struct MasterSwitch: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                Text(isOn ? "On" : "Off").font(.system(size: 13, weight: .semibold)).foregroundStyle(isOn ? Ink.primary : Ink.secondary)
                SwitchShape(isOn: isOn, tint: accent)
            }
            .padding(.leading, 16).padding(.trailing, 11).frame(height: 40)
        }
        .buttonStyle(LiftButton(radius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction { isOn.toggle() }
    }
}

private func openPrivacy(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
}

// MARK: General

struct GeneralPage: View {
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.closed
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    private var login: Binding<Bool> {
        Binding { opensAtLogin } set: { on in
            try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    var body: some View {
        PageLayout(page: .general, stage: Stage(preview: preview, prefs: prefs, scene: $scene, isLive: true)) {
            HStack(spacing: 10) {
                PictureChoice(title: "Open on hover", isOn: prefs.openGesture == .hover) { prefs.openGesture = .hover } picture: {
                    GesturePicture(symbol: "cursorarrow.motionlines", isOpen: true)
                }
                PictureChoice(title: "Open on click", isOn: prefs.openGesture == .click) { prefs.openGesture = .click } picture: {
                    GesturePicture(symbol: "cursorarrow.rays", isOpen: false)
                }
            }
            Tiles {
                ToggleTile(symbol: "power", color: .green, title: "Open at login", isOn: login)
                ToggleTile(symbol: "menubar.rectangle", color: .blue, title: "Menu bar icon", isOn: $prefs.menuBarIcon)
                ToggleTile(symbol: "hand.tap.fill", color: .orange, title: "Haptic feedback", note: "A tap in the trackpad", isOn: $prefs.haptics)
                ToggleTile(symbol: "moon.fill", color: .indigo, title: "Quiet in full screen", note: "No music or timer beside it", isOn: $prefs.quietInFullScreen)
                ToggleTile(symbol: "display.2", color: .teal, title: "On every display", note: "A slim handle without a notch", isOn: $prefs.allDisplays)
            }
        }
    }
}

/// The notch, the pointer, and what one does to the other.
private struct GesturePicture: View {
    let symbol: String
    let isOpen: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Wallpaper()
            IslandShape(flare: 4, radius: isOpen ? 12 : 6, floats: false).fill(.black).frame(width: isOpen ? 168 : 74, height: isOpen ? 42 : 15)
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                .offset(x: isOpen ? 4 : 10, y: isOpen ? 24 : 12)
        }
    }
}

// MARK: Appearance

struct LookPage: View {
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.tools

    var body: some View {
        PageLayout(page: .look, stage: Stage(preview: preview, prefs: prefs, scene: $scene,
                                             choices: [("Tools", .tools), ("Music", .home), ("Closed", .closed)])) {
            HStack(spacing: 10) {
                PictureChoice(title: "Black", isOn: prefs.surface == .black) { prefs.surface = .black } picture: { SurfacePicture(isGlass: false) }
                PictureChoice(title: "Smoked glass", isOn: prefs.surface == .smoke) { prefs.surface = .smoke } picture: { SurfacePicture(isGlass: true) }
            }
            HStack(spacing: 0) {
                TileLabel(symbol: "paintpalette.fill", color: SettingsPage.look.color, title: "Accent", note: prefs.accent.rawValue.capitalized) {
                    HStack(spacing: 10) { ForEach(Accent.allCases) { swatch($0) } }
                }
            }
            .modifier(LiftSurface())
        }
    }

    private func swatch(_ accent: Accent) -> some View {
        let isOn = prefs.accent == accent
        return Button { prefs.accent = accent } label: {
            Circle().fill(accent.color).frame(width: 28, height: 28)
                .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black) } }
                .padding(4)
                .overlay { Circle().strokeBorder(accent.color, lineWidth: 2).opacity(isOn ? 0.75 : 0) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accent.rawValue.capitalized)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

private struct SurfacePicture: View {
    let isGlass: Bool

    var body: some View {
        let shape = IslandShape(flare: 5, radius: 14, floats: false)
        ZStack(alignment: .top) {
            Wallpaper()
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0.2), .init(color: .black.opacity(isGlass ? 0.38 : 1), location: 0.85)],
                                      startPoint: .top, endPoint: .bottom))
                .frame(width: 176, height: 54)
                .overlay {
                    HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.16)) } }
                        .padding(.horizontal, 15).padding(.top, 18).padding(.bottom, 9)
                }
        }
    }
}

// MARK: Music

struct MusicPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.home

    var body: some View {
        PageLayout(page: .music, stage: Stage(preview: preview, prefs: prefs, scene: $scene,
                                              choices: [("Open", .home), ("Closed", .closed), ("New song", .song)], isOff: !prefs.music), isOn: $prefs.music) {
            if prefs.music, !model.media.isAvailable { Hint(text: "This macOS version doesn't let Corbel read what's playing.") }
            Tiles {
                ToggleTile(symbol: "bell.fill", color: SettingsPage.music.color, title: "Announce new songs", isOn: $prefs.trackNotices)
                    .onChange(of: prefs.trackNotices) { _, on in if on { scene = .song } }
                ToggleTile(symbol: "photo.fill", color: .purple, title: "Color from the cover", isOn: $prefs.coverTint)
                    .onChange(of: prefs.coverTint) { scene = .home }
            }
        }
        .onChange(of: prefs.music) { preview.show(scene, prefs: prefs) }
    }
}

// MARK: Shelf and conversion

struct ShelfPage: View {
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    let converter: ConvertService
    @State private var scene = PreviewScene.shelf
    @State private var hasFFmpeg = true

    var body: some View {
        PageLayout(page: .shelf, stage: Stage(preview: preview, prefs: prefs, scene: $scene,
                                              choices: [("Shelf", .shelf), ("Drop to convert", .convert)], isOff: !prefs.shelf), isOn: $prefs.shelf) {
            VStack(spacing: 0) {
                TileLabel(symbol: "arrow.triangle.2.circlepath", color: .green, title: "Convert files", note: note) { engine }
                HStack(spacing: 8) {
                    ForEach([("photo", "HEIC", "JPG"), ("doc.text", "DOCX", "PDF"), ("film", "MP4", "GIF"), ("tablecells", "CSV", "XLSX")], id: \.1) { example in
                        HStack(spacing: 5) {
                            Image(systemName: example.0).foregroundStyle(Ink.secondary)
                            Text(example.1)
                            Image(systemName: "arrow.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Ink.tertiary)
                            Text(example.2)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .background(Ink.fill, in: .rect(cornerRadius: 9, style: .continuous))
                    }
                }
                .padding(.horizontal, 13).padding(.bottom, 13)
                .accessibilityHidden(true)
            }
            .modifier(LiftSurface())
            if converter.cli != nil, !hasFFmpeg {
                Hint(text: "Video and audio also need ffmpeg.", button: "Copy Install Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("brew install ffmpeg", forType: .string)
                }
            }
        }
        .onAppear {
            converter.find()
            hasFFmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].contains(where: FileManager.default.isExecutableFile)
        }
    }

    private var note: String {
        switch converter.engine {
        case .missing: "Uses Filee, free, \(ConvertService.downloadSize)"
        case .installing(let fraction): fraction.map { "Getting Filee, \(Int($0 * 100))%" } ?? "Setting up Filee…"
        case .ready: "Done by Filee, on this Mac"
        case .failed(let reason): reason
        }
    }

    @ViewBuilder private var engine: some View {
        let get = { () -> Void in Task { await converter.install() } }
        switch converter.engine {
        case .missing: Button("Get Filee", action: get).buttonStyle(PillButton(prominent: true))
        case .failed: Button("Try Again", action: get).buttonStyle(PillButton(prominent: true))
        case .installing(let fraction):
            if let fraction { ProgressRing(value: fraction, width: 3).frame(width: 22, height: 22) } else { ProgressView().controlSize(.small) }
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
            if converter.ownsEngine { Button("Remove") { converter.uninstall() }.buttonStyle(PillButton()) }
        }
    }
}

// MARK: Clipboard

struct ClipboardPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.clipboard

    var body: some View {
        let count = model.clipboard.history.clips.count { !$0.isPinned }
        PageLayout(page: .clipboard, stage: Stage(preview: preview, prefs: prefs, scene: $scene, isOff: !prefs.clipboard), isOn: $prefs.clipboard) {
            if prefs.clipboard, model.clipboard.needsPermission {
                Hint(text: "macOS is keeping the clipboard private from Corbel.", button: "Allow…") { openPrivacy("Privacy_Pasteboard") }
            }
            HStack(spacing: 10) {
                fact("memorychip.fill", "Memory only", "Gone when Corbel quits")
                fact("key.fill", "No passwords", "Marked ones are skipped")
                fact("clock.arrow.circlepath", "Up to \(model.clipboard.history.limit)", "Pinned ones stay")
            }
            ActionTile(symbol: "trash.fill", color: .red, title: "Clear history", note: count == 0 ? "Nothing to clear" : "\(count) item\(count == 1 ? "" : "s"), pinned ones stay") {
                model.clipboard.clear()
            } trailing: { Pill("Clear") }
                .disabled(count == 0)
        }
    }

    private func fact(_ symbol: String, _ title: String, _ note: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(SettingsPage.clipboard.color).frame(height: 24)
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.primary)
            Text(note).font(.system(size: 11)).foregroundStyle(Ink.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity).frame(height: 92)
        .modifier(LiftSurface())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Today

struct TodayPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.today

    var body: some View {
        PageLayout(page: .today, stage: Stage(preview: preview, prefs: prefs, scene: $scene)) {
            Tiles {
                ToggleTile(symbol: "calendar", color: SettingsPage.today.color, title: "Next event", note: "With a reminder and Join", isOn: $prefs.calendar)
                ToggleTile(symbol: "cloud.sun.fill", color: .blue, title: "Weather", note: prefs.weather ? prefs.place?.name ?? "Pick a city below" : "", isOn: $prefs.weather)
            }
            if prefs.calendar, model.calendar.isDenied {
                Hint(text: "Corbel isn't allowed to see your calendar.", button: "Allow…") { openPrivacy("Privacy_Calendars") }
            }
            if prefs.weather {
                PlacePicker(prefs: prefs)
                Link("Weather by Open-Meteo", destination: URL(string: "https://open-meteo.com")!)
                    .font(.system(size: 11)).foregroundStyle(Ink.tertiary).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

private struct PlacePicker: View {
    @Bindable var prefs: Prefs
    @State private var query = ""
    @State private var results: [Place] = []
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Badge(symbol: "mappin.and.ellipse", color: .green)
                if let place = prefs.place {
                    Text(place.name).font(.system(size: 13, weight: .semibold))
                    Button("Change") { prefs.place = nil; isSearching = true }.buttonStyle(PillButton())
                } else {
                    TextField("Search for a city", text: $query).textFieldStyle(.plain).font(.system(size: 13)).focused($isSearching)
                }
                Spacer(minLength: 8)
                HStack(spacing: 2) { unit("°C", false); unit("°F", true) }.padding(3).background(Ink.fill, in: .capsule)
            }
            .padding(.horizontal, 13).frame(height: 58)
            ForEach(prefs.place == nil ? results : []) { result in
                Button { prefs.place = result; results = []; query = "" } label: {
                    HStack(spacing: 6) {
                        Text(result.name).fontWeight(.semibold)
                        Text(result.detail).foregroundStyle(Ink.secondary)
                        Spacer()
                    }
                    .font(.system(size: 12.5)).lineLimit(1).padding(.leading, 54).padding(.trailing, 13).frame(height: 34).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, prefs.place == nil && !results.isEmpty ? 8 : 0)
        .modifier(LiftSurface())
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await WeatherService.search(query)
            if !Task.isCancelled { results = found }
        }
    }

    private func unit(_ title: String, _ value: Bool) -> some View {
        let isOn = prefs.fahrenheit == value
        return Button { prefs.fahrenheit = value } label: {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(isOn ? .black : Ink.secondary)
                .frame(width: 36, height: 24).background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value ? "Fahrenheit" : "Celsius")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Tools

struct ToolsPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.tools

    var body: some View {
        PageLayout(page: .tools, stage: Stage(preview: preview, prefs: prefs, scene: $scene, choices: [("Tools", .tools), ("Eye break", .eyes)])) {
            Tiles {
                ToggleTile(symbol: "eye.fill", color: SettingsPage.tools.color, title: "Eye breaks", note: "20 seconds, every 20 minutes", isOn: $prefs.eyeBreaks)
                    .onChange(of: prefs.eyeBreaks) { _, on in if on { scene = .eyes } }
                ActionTile(symbol: "timer", color: .orange, title: "Focus timer", note: model.timer == nil ? "25 minutes" : "Running") {
                    model.timer == nil ? model.startTimer(minutes: 25) : model.cancelTimer()
                } trailing: { Pill(model.timer == nil ? "Start" : "Stop") }
            }
        }
    }
}

// MARK: Volume and power

struct AlertsPage: View {
    @Bindable var prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.volume
    @State private var isTrusted = MediaKeyTap.isTrusted

    var body: some View {
        PageLayout(page: .alerts, stage: Stage(preview: preview, prefs: prefs, scene: $scene,
                                               choices: [("Volume", .volume), ("Power", .battery), ("Audio output", .output)])) {
            Tiles {
                ToggleTile(symbol: "speaker.wave.2.fill", color: SettingsPage.alerts.color, title: "Volume", isOn: $prefs.volumeHUD)
                    .onHover { if $0 { scene = .volume } }
                ToggleTile(symbol: "battery.75percent", color: .green, title: "Battery and power", isOn: $prefs.powerNotices)
                    .onHover { if $0 { scene = .battery } }
                ToggleTile(symbol: "headphones", color: .gray, title: "Audio output", note: "When it changes", isOn: $prefs.deviceNotices)
                    .onHover { if $0 { scene = .output } }
                ToggleTile(symbol: "rectangle.on.rectangle.slash.fill", color: .indigo, title: "Hide the macOS overlay", note: "Volume and brightness", isOn: $prefs.replaceSystemHUD)
                    .onHover { if $0 { scene = .volume } }
                    .disabled(!prefs.volumeHUD)
                    .opacity(prefs.volumeHUD ? 1 : 0.4)
            }
            if prefs.volumeHUD, prefs.replaceSystemHUD, !isTrusted {
                Hint(text: "Handling those keys needs the Accessibility permission.", button: "Allow…") {
                    MediaKeyTap.requestTrust()
                    openPrivacy("Privacy_Accessibility")
                }
            }
        }
        .task(id: prefs.replaceSystemHUD) {
            while !Task.isCancelled, prefs.replaceSystemHUD, !isTrusted {
                try? await Task.sleep(for: .seconds(1))
                isTrusted = MediaKeyTap.isTrusted
            }
        }
    }
}

// MARK: Keep awake

struct AwakePage: View {
    let model: AppModel
    @Bindable var prefs: Prefs

    var body: some View {
        let awake = model.awake
        PageLayout(page: .awake, stage: nil) {
            LidStage(model: model, prefs: prefs)
            Tiles {
                ToggleTile(symbol: "cup.and.saucer.fill", color: SettingsPage.awake.color, title: "Keep awake", note: "The screen stays on too",
                           isOn: Binding { awake.isOn } set: { _ in awake.toggle() })
                ToggleTile(symbol: "sparkles", color: SettingsPage.look.color, title: "While agents work", note: agentsNote, isOn: $prefs.awakeForAgents)
            }
            if awake.hasLid {
                ToggleTile(symbol: "infinity", color: SettingsPage.alerts.color, title: "Non-stop", note: nonStopNote, isOn: $prefs.nonStop)
                if awake.hasSensor {
                    TileLabel(symbol: "macbook", color: .gray, title: "Screen goes dark at", note: "Or drag the handle above") {
                        Segments(label: "Screen goes dark at", choices: [30, 45, 60, 75].map { ($0, "\($0)°") }, selection: prefs.darkAngle) { prefs.darkAngle = $0 }
                    }
                    .modifier(LiftSurface(isLifted: false))
                }
                if prefs.nonStop {
                    Hint(text: "Leave it on a desk. A closed Mac that is working gets too hot in a bag.", symbol: "thermometer.high")
                }
            }
        }
    }

    private var agentsNote: String {
        guard prefs.awakeForAgents else { return "Hermes, Claude Code, Codex…" }
        return model.awake.agents.isEmpty ? "None is working right now" : model.awake.agents.map(\.name).joined(separator: ", ") + " now"
    }

    private var nonStopNote: String {
        prefs.awakeForAgents && !model.awake.isOn ? "Lid closed: goes on until your agents are done" : "Goes on with the lid closed, down to \(AwakePlan.reserve)% battery"
    }
}

/// The Mac from the side, with its lid the way it is right now. The handle sets where the screen goes dark.
private struct LidStage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    @State private var isDragging = false
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size = CGSize(width: 336, height: 196)
    private static let hinge = CGPoint(x: 206, y: 164)
    private static let reach: CGFloat = 146

    var body: some View {
        ZStack {
            Wallpaper()
            HStack(spacing: 22) {
                mac
                VStack(alignment: .leading, spacing: 13) {
                    if model.awake.hasSensor { stat(model.awake.lidAngle.map { "\($0)°" }, "Lid now") }
                    if usesAngle { stat("\(prefs.darkAngle)°", "Screen goes dark") }
                    Label(status.text, systemImage: status.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 12).frame(height: 26).background(.black.opacity(0.42), in: .capsule)
                }
                .frame(width: 196, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity).frame(height: Stage.height)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10)) }
        .task {
            while !Task.isCancelled {
                model.awake.readLid()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private var usesAngle: Bool { model.awake.hasLid && model.awake.hasSensor }
    private var lid: Double { Double(model.awake.lidAngle ?? 104) }
    private var isDark: Bool { usesAngle && prefs.nonStop && lid < Double(prefs.darkAngle) }

    private var mac: some View {
        ZStack(alignment: .topLeading) {
            if usesAngle {
                Group {
                    wedge(to: Double(prefs.darkAngle)).fill(.black.opacity(0.34))
                    arc(from: 0, to: 125).stroke(.white.opacity(0.22), style: .init(lineWidth: 3, lineCap: .round))
                    arc(from: 0, to: Double(prefs.darkAngle)).stroke(accent, style: .init(lineWidth: 3, lineCap: .round))
                }
                .opacity(prefs.nonStop || isDragging ? 1 : 0.55)
            }
            // Lid, hinge on its right end.
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.66)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) { Capsule().fill(isDark ? .black : Color(red: 0.55, green: 0.80, blue: 1)).frame(height: 2.5).padding(.horizontal, 7) }
                .frame(width: 128, height: 7)
                .rotationEffect(.degrees(lid), anchor: .trailing)
                .offset(x: Self.hinge.x - 128, y: Self.hinge.y - 3.5)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: lid)
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.56)], startPoint: .top, endPoint: .bottom))
                .frame(width: 136, height: 10)
                .offset(x: Self.hinge.x - 132, y: Self.hinge.y + 4)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 5)
            if usesAngle { handle }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityHidden(!usesAngle)
    }

    private var handle: some View {
        let spot = point(Double(prefs.darkAngle), Self.reach)
        return ZStack {
            Circle().fill(.white).frame(width: 24, height: 24).shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            Image(systemName: "moon.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.black.opacity(0.8))
        }
        .scaleEffect(isDragging ? 1.18 : 1)
        .frame(width: 44, height: 44).contentShape(.circle)
        .position(spot)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("mac")).onChanged { drag in
            isDragging = true
            let angle = atan2(Self.hinge.y - drag.location.y, Self.hinge.x - drag.location.x) * 180 / .pi
            // Behind or below the Mac counts as the nearest end.
            set(Int(((angle < -90 ? 180 : angle) / 5).rounded()) * 5)
        }.onEnded { _ in isDragging = false })
        .frame(width: Self.size.width, height: Self.size.height)
        .coordinateSpace(.named("mac"))
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isDragging)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: prefs.darkAngle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen goes dark at")
        .accessibilityValue("\(prefs.darkAngle) degrees")
        .accessibilityAdjustableAction { set(prefs.darkAngle + ($0 == .increment ? 5 : -5)) }
    }

    private func set(_ angle: Int) {
        let angle = min(LidDimmer.angles.upperBound, max(LidDimmer.angles.lowerBound, angle))
        guard angle != prefs.darkAngle else { return }
        prefs.darkAngle = angle
        if isDragging, prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    /// 0° is the closed lid, pointing left.
    private func point(_ angle: Double, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: Self.hinge.x - cos(angle * .pi / 180) * radius, y: Self.hinge.y - sin(angle * .pi / 180) * radius)
    }

    private func arc(from: Double, to: Double) -> Path {
        Path { $0.addArc(center: Self.hinge, radius: Self.reach, startAngle: .degrees(180 + from), endAngle: .degrees(180 + to), clockwise: false) }
    }

    private func wedge(to angle: Double) -> Path {
        Path {
            $0.move(to: Self.hinge)
            $0.addArc(center: Self.hinge, radius: Self.reach, startAngle: .degrees(180), endAngle: .degrees(180 + angle), clockwise: false)
            $0.closeSubpath()
        }
    }

    private var status: (text: String, symbol: String) {
        let awake = model.awake
        if awake.holdsLid { return (awake.isOn ? "Lid open or closed" : awake.summary, "infinity") }
        return (awake.summary, awake.isAwake ? "cup.and.saucer.fill" : "moon.zzz.fill")
    }

    private func stat(_ value: String?, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value ?? "–").font(.system(size: 25, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        }
        .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Battery

struct BatteryPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs

    var body: some View {
        let battery = model.battery
        PageLayout(page: .battery, stage: nil) {
            BatteryStage(model: model)
            if !battery.chargeLimits.isEmpty {
                TileLabel(symbol: "battery.75percent", color: SettingsPage.battery.color, title: "Stop charging at", note: "macOS keeps to it, also asleep") {
                    Segments(label: "Stop charging at", choices: battery.chargeLimits.map { ($0, "\($0)%") }, selection: battery.chargeLimit) { battery.setChargeLimit($0) }
                }
                .modifier(LiftSurface(isLifted: false))
            }
            if battery.offersPause {
                ToggleTile(symbol: "thermometer.high", color: .orange, title: "Don't charge while hot", note: pauseNote, isOn: pausesWhenHot)
                    .disabled(battery.isInstalling)
                TileLabel(symbol: "flame.fill", color: .red, title: "Hot means", note: "Goes on \(margin)° below") {
                    Segments(label: "Hot means", choices: [33, 35, 38].map { ($0, model.degrees(Double($0))) }, selection: prefs.heatLimit) { prefs.heatLimit = $0 }
                }
                .modifier(LiftSurface(isLifted: false))
                .disabled(!pausesWhenHot.wrappedValue)
                .opacity(pausesWhenHot.wrappedValue ? 1 : 0.4)
                if battery.isIgnored { Hint(text: "The battery is hot, but charging can't be paused right now.") }
                if battery.canPause, !prefs.heatPause {
                    Hint(text: "The helper that pauses charging is still installed.", symbol: "gearshape.fill", color: Ink.secondary, button: "Remove") {
                        Task { await battery.removeHelper() }
                    }
                }
            }
        }
        .task { await battery.loadDetails() }
        .task {
            while !Task.isCancelled {
                battery.readTemperature()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// The first time this installs the helper. Cancel the password and it stays off.
    private var pausesWhenHot: Binding<Bool> {
        let battery = model.battery
        return Binding { prefs.heatPause && battery.canPause } set: { isOn in
            guard isOn, !battery.canPause else { return prefs.heatPause = isOn }
            Task { if await battery.installHelper() { prefs.heatPause = true } }
        }
    }

    private var pauseNote: String {
        if model.battery.isInstalling { return "Waiting for your password" }
        return model.battery.canPause ? "Waits until the battery has cooled down" : "Installs a small helper, asks for your password once"
    }

    private var margin: Int { Int((prefs.fahrenheit ? HeatGuard.margin * 9 / 5 : HeatGuard.margin).rounded()) }
}

/// The battery as it is right now, with the line it charges to.
private struct BatteryStage: View {
    let model: AppModel

    var body: some View {
        let battery = model.battery
        ZStack {
            Wallpaper()
            HStack(spacing: 34) {
                VStack(spacing: 12) {
                    cell
                    Label(status.text, systemImage: status.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 26).background(.black.opacity(0.42), in: .capsule)
                }
                VStack(alignment: .leading, spacing: 13) {
                    stat(battery.health.map { "\($0)%" }, "Health")
                    stat(battery.cycles.map(String.init), "Charge cycles")
                    stat(battery.temperature.map(model.degrees), "Temperature")
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: Stage.height)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10)) }
    }

    private static let size = CGSize(width: 284, height: 122)

    private var cell: some View {
        let percent = model.power.state?.percent ?? 0
        let inner = Self.size.width - 16
        return HStack(spacing: 5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.black.opacity(0.62))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [color.mix(.white, 0.18), color], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(40, inner * CGFloat(percent) / 100)).padding(8)
                if let limit = model.battery.chargeLimit, limit < 100 {
                    Capsule().fill(.white.opacity(0.85)).frame(width: 2.5, height: Self.size.height - 40)
                        .offset(x: 8 + inner * CGFloat(limit) / 100 - 1)
                }
                Text("\(percent)%").font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .padding(.leading, 26)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            Capsule().fill(.black.opacity(0.62)).frame(width: 7, height: 42)
        }
        .animation(.easeOut(duration: 0.25), value: model.battery.chargeLimit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(percent)%")
    }

    private var color: Color {
        if model.battery.isPaused { return Color(red: 0.93, green: 0.55, blue: 0.20) }
        return (model.power.state?.percent ?? 100) <= 20 ? Color(red: 0.88, green: 0.28, blue: 0.26) : SettingsPage.battery.color
    }

    private var status: (text: String, symbol: String) {
        guard let power = model.power.state else { return ("No battery", "powerplug.fill") }
        if model.battery.isPaused { return ("Too hot, charging waits", "thermometer.high") }
        if power.isCharging { return ("Charging", "bolt.fill") }
        if power.isPluggedIn { return (power.percent >= model.battery.chargeLimit ?? 100 ? "Charged to your limit" : "Plugged in, not charging", "powerplug.fill") }
        return ("On battery", "battery.75percent")
    }

    private func stat(_ value: String?, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value ?? "–").font(.system(size: 25, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        }
        .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
        .frame(width: 104, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Shortcuts

struct ShortcutsPage: View {
    let prefs: Prefs
    let preview: IslandPreview
    @State private var scene = PreviewScene.closed

    var body: some View {
        PageLayout(page: .shortcuts, stage: Stage(preview: preview, prefs: prefs, scene: $scene)) {
            VStack(spacing: 8) {
                row("macwindow", .gray, "Open or close", ["⌃", "⌥", "N"], .home)
                row("doc.on.clipboard.fill", SettingsPage.clipboard.color, "Clipboard, ready to search", ["⌃", "⌥", "V"], .clipboard)
                row("tray.fill", SettingsPage.shelf.color, "Shelf", ["⌃", "⌥", "S"], .shelf)
                row("hand.draw.fill", .teal, "Open with two fingers on the notch", ["Swipe down"], .home)
                row("xmark", .red, "Close", ["esc", "Swipe up"], .closed)
            }
        }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ keys: [String], _ target: PreviewScene) -> some View {
        ShortcutRow(symbol: symbol, color: color, title: title, keys: keys) { scene = target }
    }
}

private struct ShortcutRow: View {
    let symbol: String
    let color: Color
    let title: String
    let keys: [String]
    let show: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            Badge(symbol: symbol, color: color, size: 26)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
            Spacer()
            KeyCaps(keys: keys)
        }
        .padding(.horizontal, 13).frame(height: 50)
        .modifier(LiftSurface(isLifted: hovering))
        .onHover { hovering = $0; if $0 { show() } }
        .accessibilityElement(children: .combine)
    }
}

// MARK: About

struct AboutPage: View {
    @State private var update = Update.unknown

    private enum Update: Equatable { case unknown, checking, current, failed, available(String) }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    private static let repository = URL(string: "https://github.com/MrHakan/corbel")!

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112).shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                Text("Corbel").font(.system(size: 28, weight: .bold)).foregroundStyle(Ink.primary)
                Text("Version \(Self.version)").font(.system(size: 13)).foregroundStyle(Ink.secondary)
                updateButton.padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
            VStack(alignment: .leading, spacing: 10) {
                Tiles {
                    link("chevron.left.forwardslash.chevron.right", .gray, "Source code", "GitHub, MIT License", Self.repository)
                    link("ladybug.fill", .red, "Report a problem", "GitHub Issues", Self.repository.appending(path: "issues"))
                }
                Text("Made with").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary).padding(.leading, 4).padding(.top, 6)
                Tiles {
                    link("music.note", SettingsPage.music.color, "mediaremote-adapter", "Jonas van den Berg, BSD-3-Clause", URL(string: "https://github.com/ungive/mediaremote-adapter")!)
                    link("arrow.triangle.2.circlepath", .green, "Filee", "Myeonggu Kim, MIT", URL(string: "https://github.com/KnifeLemon/Filee")!)
                    link("cloud.sun.fill", .blue, "Open-Meteo", "Weather data, CC BY 4.0", URL(string: "https://open-meteo.com")!)
                }
            }
        }
    }

    @ViewBuilder private var updateButton: some View {
        switch update {
        case .unknown: Button("Check for Updates") { Task { await check() } }.buttonStyle(PillButton(prominent: true))
        case .checking: ProgressView().controlSize(.small).frame(height: 26)
        case .current: Label("You're up to date", systemImage: "checkmark.circle.fill").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.green).frame(height: 26)
        case .failed: Button("Couldn't reach GitHub, try again") { Task { await check() } }.buttonStyle(PillButton())
        case .available(let version):
            Button("Get \(version)") { NSWorkspace.shared.open(Self.repository.appending(path: "releases/latest")) }.buttonStyle(PillButton(prominent: true))
        }
    }

    private func link(_ symbol: String, _ color: Color, _ title: String, _ note: String, _ url: URL) -> some View {
        ActionTile(symbol: symbol, color: color, title: title, note: note) { NSWorkspace.shared.open(url) } trailing: {
            Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary)
        }
    }

    private func check() async {
        struct Release: Decodable { var tag_name: String }
        update = .checking
        let url = URL(string: "https://api.github.com/repos/MrHakan/corbel/releases/latest")!
        guard let (data, _) = try? await URLSession.shared.data(from: url), let release = try? JSONDecoder().decode(Release.self, from: data) else {
            update = .failed
            return
        }
        let latest = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        update = latest.compare(Self.version, options: .numeric) == .orderedDescending ? .available(latest) : .current
    }
}
