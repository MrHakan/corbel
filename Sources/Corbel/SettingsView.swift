import CorbelCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var page: Page? = .general

    enum Page: String, CaseIterable, Identifiable {
        case general, features, look, shortcuts, about
        var id: String { rawValue }

        var title: String { self == .look ? "Appearance" : rawValue.capitalized }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .features: "square.grid.2x2"
            case .look: "paintpalette"
            case .shortcuts: "keyboard"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { Label($0.title, systemImage: $0.symbol).tag($0) }
                .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch page ?? .general {
                case .general: GeneralPage(prefs: model.prefs)
                case .features: FeaturesPage(model: model, prefs: model.prefs)
                case .look: LookPage(prefs: model.prefs)
                case .shortcuts: ShortcutsPage()
                case .about: AboutPage()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((page ?? .general).title)
        }
        .frame(width: 680, height: 520)
    }
}

private struct GeneralPage: View {
    @Bindable var prefs: Prefs
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        opensAtLogin = SMAppService.mainApp.status == .enabled
                    }
                Toggle("Show icon in the menu bar", isOn: $prefs.menuBarIcon)
            }
            Section {
                Picker("Open with", selection: $prefs.openGesture) {
                    Text("Hover").tag(OpenGesture.hover)
                    Text("Click").tag(OpenGesture.click)
                }
                Toggle("Haptic feedback", isOn: $prefs.haptics)
                Toggle("Stay quiet in full screen", isOn: $prefs.quietInFullScreen)
                Toggle("Show on every display", isOn: $prefs.allDisplays)
            } header: { Text("Island") } footer: {
                Text("Displays without a notch get a slim handle at the top edge.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct FeaturesPage: View {
    let model: AppModel
    @Bindable var prefs: Prefs
    @State private var isTrusted = MediaKeyTap.isTrusted

    var body: some View {
        Form {
            Section("Music") {
                Toggle("Now Playing", isOn: $prefs.music)
                Toggle("Announce new songs", isOn: $prefs.trackNotices).disabled(!prefs.music)
                if !model.media.isAvailable {
                    Text("This macOS version doesn't let Corbel read what's playing.").foregroundStyle(.secondary)
                }
            }
            Section("Files and clipboard") {
                Toggle("Shelf", isOn: $prefs.shelf)
                Toggle("Clipboard history", isOn: $prefs.clipboard)
            }
            ConversionSection(converter: model.shelf.converter)
            Section {
                Toggle("Volume level", isOn: $prefs.volumeHUD)
                Toggle("Replace the macOS volume and brightness overlay", isOn: $prefs.replaceSystemHUD)
                    .disabled(!prefs.volumeHUD)
                    .onChange(of: prefs.replaceSystemHUD) { _, on in if on, !MediaKeyTap.isTrusted { MediaKeyTap.requestTrust() } }
                if prefs.replaceSystemHUD, !isTrusted {
                    Label("Waiting for the Accessibility permission in System Settings", systemImage: "hand.raised").foregroundStyle(.secondary)
                }
                Toggle("Battery and power", isOn: $prefs.powerNotices)
                Toggle("Audio output changes", isOn: $prefs.deviceNotices)
            } header: { Text("System") } footer: {
                Text("Replacing the overlay needs Accessibility, because Corbel then handles those keys itself.").foregroundStyle(.secondary)
            }
            Section("Calendar") {
                Toggle("Next event and reminders", isOn: $prefs.calendar)
                if model.calendar.isDenied {
                    Text("Allow Corbel under Privacy & Security, Calendars.").foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Weather", isOn: $prefs.weather)
                if prefs.weather {
                    PlacePicker(place: $prefs.place)
                    Toggle("Fahrenheit", isOn: $prefs.fahrenheit)
                }
            } header: { Text("Weather") } footer: {
                if prefs.weather { Text("Data by [Open-Meteo](https://open-meteo.com). Only the coordinates of the city you pick are sent.").foregroundStyle(.secondary) }
            }
            Section("Wellbeing") { Toggle("Eye breaks every 20 minutes", isOn: $prefs.eyeBreaks) }
        }
        .task(id: prefs.replaceSystemHUD) {
            while !Task.isCancelled, prefs.replaceSystemHUD, !isTrusted {
                try? await Task.sleep(for: .seconds(1))
                isTrusted = MediaKeyTap.isTrusted
            }
        }
    }
}

private struct ConversionSection: View {
    let converter: ConvertService

    var body: some View {
        Section {
            LabeledContent("Filee") {
                switch converter.engine {
                case .missing: Button("Get Filee") { get() }
                case .installing(let fraction):
                    if let fraction { ProgressView(value: fraction).frame(width: 140) } else { ProgressView().controlSize(.small) }
                case .ready:
                    if converter.ownsEngine {
                        Button("Remove") { converter.uninstall() }
                    } else {
                        Text("Uses the installed app").foregroundStyle(.secondary)
                    }
                case .failed(let reason):
                    HStack { Text(reason).foregroundStyle(.secondary); Button("Try Again") { get() } }
                }
            }
        } header: { Text("File conversion") } footer: {
            Text("Drag a file to the island and drop it on a format. [Filee](https://github.com/KnifeLemon/Filee) by KnifeLemon does the converting, on your Mac; it is free and \(ConvertService.downloadSize) to download. Video and audio also need ffmpeg, for example from Homebrew.")
                .foregroundStyle(.secondary)
        }
        .onAppear { converter.find() }
    }

    private func get() { Task { await converter.install() } }
}

private struct PlacePicker: View {
    @Binding var place: Place?
    @State private var query = ""
    @State private var results: [Place] = []

    var body: some View {
        if let place {
            LabeledContent("City") {
                HStack {
                    Text(place.name)
                    Button("Change") { self.place = nil }
                }
            }
        } else {
            TextField("City", text: $query, prompt: Text("Search for a city"))
                .task(id: query) {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    let found = await WeatherService.search(query)
                    if !Task.isCancelled { results = found }
                }
            ForEach(results) { result in
                Button { place = result; results = []; query = "" } label: {
                    HStack { Text(result.name); Text(result.detail).foregroundStyle(.secondary); Spacer() }.contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct LookPage: View {
    @Bindable var prefs: Prefs

    var body: some View {
        Form {
            Section {
                Picker("Surface", selection: $prefs.surface) {
                    Text("Black").tag(Surface.black)
                    Text("Smoked glass").tag(Surface.smoke)
                }
                Picker("Accent", selection: $prefs.accent) {
                    ForEach(Accent.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                Toggle("Color music with its cover", isOn: $prefs.coverTint)
            } footer: {
                Text("Smoked glass stays black beside the camera and clears towards the bottom.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct ShortcutsPage: View {
    private let rows = [("Open or close the island", "⌃⌥N"), ("Clipboard history", "⌃⌥V"), ("Shelf", "⌃⌥S"),
                        ("Close", "esc")]

    var body: some View {
        Form {
            Section {
                ForEach(rows, id: \.0) { row in LabeledContent(row.0) { Text(row.1).font(.body.monospaced()) } }
            } footer: {
                Text("Two fingers down on the island opens it, two fingers up closes it. In the clipboard, type to search and press Return to copy the first match.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct AboutPage: View {
    @State private var status = ""

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Corbel").font(.title2.weight(.semibold))
                        Text("Version \(Self.version)").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Updates") {
                    HStack {
                        Text(status).foregroundStyle(.secondary)
                        Button("Check Now") { Task { await check() } }
                    }
                }
                Link("Source code on GitHub", destination: URL(string: "https://github.com/MrHakan/corbel")!)
            } footer: {
                Text("MIT License. Now Playing uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD-3-Clause), conversion [Filee](https://github.com/KnifeLemon/Filee) by Myeonggu Kim (MIT).")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func check() async {
        struct Release: Decodable { var tag_name: String }
        status = "Checking…"
        let url = URL(string: "https://api.github.com/repos/MrHakan/corbel/releases/latest")!
        guard let (data, _) = try? await URLSession.shared.data(from: url), let release = try? JSONDecoder().decode(Release.self, from: data) else {
            status = "Couldn't reach GitHub"
            return
        }
        let latest = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        if latest.compare(Self.version, options: .numeric) == .orderedDescending {
            status = "Version \(latest) is available"
            NSWorkspace.shared.open(URL(string: "https://github.com/MrHakan/corbel/releases/latest")!)
        } else {
            status = "You're up to date"
        }
    }
}
