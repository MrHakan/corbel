import AppKit
import CorbelCore
import EventKit
import Observation
import SwiftUI

struct Upcoming: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var color: Color
    var meeting: URL?
}

@MainActor @Observable
final class CalendarService {
    private(set) var events: [Upcoming] = []
    private(set) var isDenied = false
    @ObservationIgnored var onReminder: (Upcoming) -> Void = { _ in }
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var reminded: Set<String> = []

    func start() {
        guard store == nil else { return }
        let store = EKEventStore()
        self.store = store
        Task { [weak self] in
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            guard let self, self.store === store else { return }
            isDenied = !granted
            guard granted else { self.store = nil; return }
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 5
            self.timer = timer
            refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        store = nil
        events = []
    }

    private func tick() {
        let now = Date()
        if events.contains(where: { $0.end <= now }) { refresh() }
        for event in events where !reminded.contains(event.id) {
            let lead = event.start.timeIntervalSince(now)
            guard lead > -60, lead <= 5 * 60 else { continue }
            reminded.insert(event.id)
            onReminder(event)
        }
    }

    private func refresh() {
        guard let store else { return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay && $0.status != .canceled && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map { event in
                Upcoming(id: "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)", title: event.title ?? "Event",
                         start: event.startDate, end: event.endDate, color: Color(nsColor: event.calendar.color),
                         meeting: Meetings.link(in: [event.url?.absoluteString, event.location, event.notes]))
            }
    }

    func preview(_ events: [Upcoming]) { self.events = events }
}

@MainActor @Observable
final class WeatherService {
    private(set) var current: Weather?
    private(set) var place: Place?
    @ObservationIgnored private var fahrenheit = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wake: NSObjectProtocol?

    func start(place: Place?, fahrenheit: Bool) {
        guard let place else { return stop() }
        guard place != self.place || fahrenheit != self.fahrenheit || timer == nil else { return }
        stop()
        self.place = place
        self.fahrenheit = fahrenheit
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 120
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self?.refresh() }
        }
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        wake = nil
        current = nil
        place = nil
    }

    private func refresh() {
        guard let place, let url = OpenMeteo.forecastURL(place, fahrenheit: fahrenheit) else { return }
        Task {
            // On failure the last reading stays until the next round.
            guard let (data, _) = try? await URLSession.shared.data(from: url), let weather = try? OpenMeteo.weather(from: data),
                  self.place == place else { return }
            current = weather
        }
    }

    static func search(_ name: String) async -> [Place] {
        guard name.count >= 2, let url = OpenMeteo.searchURL(name),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return (try? OpenMeteo.places(from: data)) ?? []
    }

    func preview(_ weather: Weather, place: Place) {
        current = weather
        self.place = place
    }
}
