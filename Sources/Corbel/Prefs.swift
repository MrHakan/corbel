import CorbelCore
import Foundation
import Observation

enum OpenGesture: String, CaseIterable, Identifiable {
    case hover, click
    var id: String { rawValue }
}

enum Surface: String, CaseIterable, Identifiable {
    case black, smoke
    var id: String { rawValue }
}

enum Accent: String, CaseIterable, Identifiable {
    case white, blue, mint, amber, rose
    var id: String { rawValue }
}

/// Every setting, saved the moment it changes.
@MainActor @Observable
final class Prefs {
    @ObservationIgnored private let store: UserDefaults

    var openGesture: OpenGesture { didSet { store.set(openGesture.rawValue, forKey: "openGesture") } }
    var allDisplays: Bool { didSet { store.set(allDisplays, forKey: "allDisplays") } }
    var quietInFullScreen: Bool { didSet { store.set(quietInFullScreen, forKey: "quietInFullScreen") } }
    var menuBarIcon: Bool { didSet { store.set(menuBarIcon, forKey: "menuBarIcon") } }
    var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    var surface: Surface { didSet { store.set(surface.rawValue, forKey: "surface") } }
    var accent: Accent { didSet { store.set(accent.rawValue, forKey: "accent") } }
    var coverTint: Bool { didSet { store.set(coverTint, forKey: "coverTint") } }

    var music: Bool { didSet { store.set(music, forKey: "music") } }
    var trackNotices: Bool { didSet { store.set(trackNotices, forKey: "trackNotices") } }
    var shelf: Bool { didSet { store.set(shelf, forKey: "shelf") } }
    var clipboard: Bool { didSet { store.set(clipboard, forKey: "clipboard") } }
    var volumeHUD: Bool { didSet { store.set(volumeHUD, forKey: "volumeHUD") } }
    var replaceSystemHUD: Bool { didSet { store.set(replaceSystemHUD, forKey: "replaceSystemHUD") } }
    var powerNotices: Bool { didSet { store.set(powerNotices, forKey: "powerNotices") } }
    var deviceNotices: Bool { didSet { store.set(deviceNotices, forKey: "deviceNotices") } }
    var heatPause: Bool { didSet { store.set(heatPause, forKey: "heatPause") } }
    /// °C
    var heatLimit: Int { didSet { store.set(heatLimit, forKey: "heatLimit") } }
    var awakeForAgents: Bool { didSet { store.set(awakeForAgents, forKey: "awakeForAgents") } }
    /// Awake also means with the lid closed.
    var nonStop: Bool { didSet { store.set(nonStop, forKey: "nonStop") } }
    /// Degrees. The lid is this far open when the screen goes dark.
    var darkAngle: Int { didSet { store.set(darkAngle, forKey: "darkAngle") } }
    var calendar: Bool { didSet { store.set(calendar, forKey: "calendar") } }
    var weather: Bool { didSet { store.set(weather, forKey: "weather") } }
    var fahrenheit: Bool { didSet { store.set(fahrenheit, forKey: "fahrenheit") } }
    var eyeBreaks: Bool { didSet { store.set(eyeBreaks, forKey: "eyeBreaks") } }
    var place: Place? {
        didSet { store.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: "place") }
    }

    init(store: UserDefaults = .standard) {
        self.store = store
        let flag = { (key: String, fallback: Bool) in store.object(forKey: key) as? Bool ?? fallback }
        openGesture = OpenGesture(rawValue: store.string(forKey: "openGesture") ?? "") ?? .hover
        allDisplays = flag("allDisplays", false)
        quietInFullScreen = flag("quietInFullScreen", true)
        menuBarIcon = flag("menuBarIcon", true)
        haptics = flag("haptics", true)
        surface = Surface(rawValue: store.string(forKey: "surface") ?? "") ?? .black
        accent = Accent(rawValue: store.string(forKey: "accent") ?? "") ?? .white
        coverTint = flag("coverTint", true)
        music = flag("music", true)
        trackNotices = flag("trackNotices", false)
        shelf = flag("shelf", true)
        clipboard = flag("clipboard", true)
        volumeHUD = flag("volumeHUD", true)
        replaceSystemHUD = flag("replaceSystemHUD", false)
        powerNotices = flag("powerNotices", true)
        deviceNotices = flag("deviceNotices", true)
        heatPause = flag("heatPause", false)
        heatLimit = store.object(forKey: "heatLimit") as? Int ?? 35
        awakeForAgents = flag("awakeForAgents", false)
        nonStop = flag("nonStop", false)
        darkAngle = min(LidDimmer.angles.upperBound, max(LidDimmer.angles.lowerBound, store.object(forKey: "darkAngle") as? Int ?? 45))
        calendar = flag("calendar", false)
        weather = flag("weather", false)
        fahrenheit = flag("fahrenheit", Locale.current.measurementSystem == .us)
        eyeBreaks = flag("eyeBreaks", false)
        place = store.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }
}
