import AppKit
import CorbelCore
import Observation
import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case home, shelf, clipboard, tools
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: "circle.grid.2x2.fill"
        case .shelf: "tray.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .tools: "timer"
        }
    }

    var title: String { rawValue.capitalized }
}

/// Something worth a moment beside or under the camera.
struct Notice: Equatable {
    var symbol: String
    var tint: Color = .white
    var title: String
    var detail: String = ""
    var link: URL?
    var linkTitle = "Join"
    /// Shows a shrinking ring until this date instead of the symbol.
    var countdownTo: Date?
    var artwork: NSImage?

    /// Opens a web link, shows a file in Finder.
    @MainActor func follow() {
        guard let link else { return }
        if link.isFileURL { NSWorkspace.shared.activateFileViewerSelecting([link]) } else { NSWorkspace.shared.open(link) }
    }
}

struct Level: Equatable {
    enum Kind { case volume, brightness }
    var kind: Kind
    var value: Double
    var isMuted = false

    var symbol: String {
        switch kind {
        case .brightness: value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if isMuted || value <= 0 { "speaker.slash.fill" }
            else if value < 0.34 { "speaker.wave.1.fill" }
            else if value < 0.67 { "speaker.wave.2.fill" }
            else { "speaker.wave.3.fill" }
        }
    }
}

enum Peek: Equatable {
    case level(Level)
    case notice(Notice)
}

extension Accent {
    var color: Color {
        switch self {
        case .white: .white
        case .blue: Color(red: 0.40, green: 0.66, blue: 1.0)
        case .mint: Color(red: 0.45, green: 0.87, blue: 0.73)
        case .amber: Color(red: 1.0, green: 0.76, blue: 0.40)
        case .rose: Color(red: 1.0, green: 0.55, blue: 0.62)
        }
    }
}

/// Shared by every display: what is going on. Where and how it shows is each island's own business.
@MainActor @Observable
final class AppModel {
    let prefs: Prefs
    let media = MediaService()
    let shelf: ShelfStore
    let clipboard = ClipboardService()
    let calendar = CalendarService()
    let weather = WeatherService()
    let power = PowerService()
    let battery = BatteryCare()
    let awake = KeepAwake()
    @ObservationIgnored let audio = AudioService()
    @ObservationIgnored let keys = MediaKeyTap()

    var peek: Peek?
    var timer: Countdown?
    var nextEyeBreak: Date?
    var openSettings: () -> Void = {}

    @ObservationIgnored private var peekEnd: DispatchWorkItem?
    @ObservationIgnored private var timerEnd: DispatchWorkItem?
    @ObservationIgnored private var eyeBreakWork: DispatchWorkItem?

    init(prefs: Prefs, shelf: ShelfStore) {
        self.prefs = prefs
        self.shelf = shelf
    }

    var tabs: [Tab] {
        Tab.allCases.filter { tab in
            switch tab {
            case .shelf: prefs.shelf
            case .clipboard: prefs.clipboard
            default: true
            }
        }
    }

    var accent: Color { prefs.accent.color }
    var mediaTint: Color { prefs.coverTint ? media.tint : accent }

    /// Music worth showing in the closed island: playing, or paused a moment ago.
    var showsMusic: Bool { prefs.music && media.isActive }

    // MARK: Services

    /// Starts and stops services to match the settings. Safe to call after every change.
    func applyPrefs() {
        prefs.music ? media.start() : media.stop()
        prefs.clipboard ? clipboard.start() : clipboard.stop()
        prefs.calendar ? calendar.start() : calendar.stop()
        prefs.weather ? weather.start(place: prefs.place, fahrenheit: prefs.fahrenheit) : weather.stop()
        if prefs.replaceSystemHUD { keys.start() } else { keys.stop() }
        prefs.heatPause && battery.canPause ? battery.start(limit: Double(prefs.heatLimit)) : battery.stop()
        awake.apply(.init(followsAgents: prefs.awakeForAgents, nonStop: prefs.nonStop, angle: prefs.darkAngle))
        scheduleEyeBreak()
    }

    func startServices() {
        media.onTrackChange = { [weak self] song in
            guard let self, prefs.trackNotices else { return }
            show(.notice(Notice(symbol: "music.note", tint: mediaTint, title: song.title, detail: song.artist, artwork: media.artwork)))
        }
        audio.onLevel = { [weak self] value, muted in
            guard let self, prefs.volumeHUD else { return }
            show(.level(Level(kind: .volume, value: value, isMuted: muted)), for: 1.4)
        }
        audio.onDevice = { [weak self] name, symbol in
            guard let self, prefs.deviceNotices else { return }
            show(.notice(Notice(symbol: symbol, title: name, detail: "Audio output")))
        }
        audio.start()
        power.onChange = { [weak self] change in
            guard let self, prefs.powerNotices else { return }
            show(.notice(change))
        }
        power.onState = { [weak self] state in
            self?.battery.powerChanged(state)
            self?.awake.powerChanged(state)
        }
        battery.onPause = { [weak self] temperature in
            guard let self else { return }
            show(.notice(Notice(symbol: "thermometer.high", tint: .orange, title: "Charging paused", detail: "Battery \(degrees(temperature))")), for: 5)
        }
        battery.onHot = { [weak self] temperature in
            guard let self else { return }
            show(.notice(Notice(symbol: "thermometer.high", tint: .red, title: "Battery is hot", detail: degrees(temperature))), for: 6)
        }
        awake.onEnd = { [weak self] in self?.prefs.nonStop = false }
        // Without an agent to follow, non-stop starts by hand and ends with Corbel.
        if !prefs.awakeForAgents { prefs.nonStop = false }
        power.start()
        keys.onVolume = { [weak self] step in self?.audio.changeVolume(by: step) ?? false }
        keys.onMute = { [weak self] in self?.audio.toggleMute() ?? false }
        keys.onBrightness = { [weak self] step in
            guard let value = Brightness.change(by: step) else { return false }
            self?.show(.level(Level(kind: .brightness, value: value)), for: 1.4)
            return true
        }
        calendar.onReminder = { [weak self] event in
            self?.show(.notice(Notice(symbol: "calendar", tint: event.color, title: event.title,
                                      detail: Clock.until(event.start, now: Date()), link: event.meeting)), for: 12)
        }
        shelf.onConverted = { [weak self] files in
            guard let self, let first = files.first else { return }
            show(.notice(Notice(symbol: "checkmark", tint: accent, title: files.count == 1 ? first.lastPathComponent : "\(files.count) files",
                                detail: "Converted", link: first, linkTitle: "Show")), for: 5)
        }
        Task.detached(priority: .background) { ConvertService.sweep() }
        applyPrefs()
    }

    func stopServices() {
        media.stop()
        shelf.converter.stop()
        keys.stop()
        awake.quit()
        battery.stop()
    }

    func degrees(_ celsius: Double) -> String { "\(Int((prefs.fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()))°" }

    // MARK: Peeks

    func show(_ next: Peek, for seconds: TimeInterval = 3.2) {
        // A volume tick must not cut an event or break notice short, but newer notices replace older ones.
        if case .level = next, case .notice(let current) = peek, current.link != nil || current.countdownTo != nil { return }
        peek = next
        peekEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func dismissPeek() {
        peekEnd?.cancel()
        peek = nil
    }

    // MARK: Timer

    func startTimer(minutes: Double) {
        timer = Countdown(minutes: minutes)
        scheduleTimerEnd()
    }

    func toggleTimer() {
        guard var current = timer else { return }
        current.isPaused ? current.resume() : current.pause()
        timer = current
        scheduleTimerEnd()
    }

    func extendTimer(minutes: Double) {
        timer?.add(minutes: minutes)
        scheduleTimerEnd()
    }

    func cancelTimer() {
        timer = nil
        timerEnd?.cancel()
    }

    private func scheduleTimerEnd() {
        timerEnd?.cancel()
        guard let timer, !timer.isPaused else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let running = self.timer, !running.isPaused else { return }
            // Sleep can make a deadline fire early or late; the stored date decides.
            guard running.remaining(at: Date()) < 0.5 else { return scheduleTimerEnd() }
            self.timer = nil
            NSSound(named: "Glass")?.play()
            show(.notice(Notice(symbol: "checkmark.circle.fill", tint: accent, title: "Time's up",
                                detail: "\(Clock.countdown(running.total)) timer")), for: 8)
        }
        timerEnd = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + timer.remaining(at: Date()), execute: work)
    }

    // MARK: Eye breaks (20 minutes of screen, 20 seconds far away)

    func scheduleEyeBreak() {
        guard prefs.eyeBreaks else {
            eyeBreakWork?.cancel()
            nextEyeBreak = nil
            return
        }
        if let nextEyeBreak, nextEyeBreak > Date(), eyeBreakWork?.isCancelled == false { return }
        planEyeBreak()
    }

    func planEyeBreak() {
        eyeBreakWork?.cancel()
        guard prefs.eyeBreaks else { return }
        nextEyeBreak = Date().addingTimeInterval(20 * 60)
        let work = DispatchWorkItem { [weak self] in
            guard let self, prefs.eyeBreaks else { return }
            // Away from the keyboard already counts as a break.
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if idle < 120 {
                show(.notice(Notice(symbol: "eye", tint: accent, title: "Look into the distance",
                                    detail: "20 seconds for your eyes", countdownTo: Date().addingTimeInterval(20))), for: 20)
            }
            planEyeBreak()
        }
        eyeBreakWork = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + 20 * 60, execute: work)
    }
}
