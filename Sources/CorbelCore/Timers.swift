import Foundation

/// A countdown that stores dates instead of ticking, so it stays right through sleep and costs nothing to run.
public struct Countdown: Equatable, Sendable {
    public private(set) var total: TimeInterval
    public private(set) var endDate: Date?
    private var pausedRemaining: TimeInterval?

    public init(minutes: Double, now: Date = Date()) {
        total = max(1, minutes * 60)
        endDate = now.addingTimeInterval(total)
    }

    public var isPaused: Bool { pausedRemaining != nil }

    public func remaining(at now: Date) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        return max(0, endDate?.timeIntervalSince(now) ?? 0)
    }

    public func progress(at now: Date) -> Double { min(1, max(0, 1 - remaining(at: now) / total)) }

    public mutating func pause(now: Date = Date()) {
        guard !isPaused else { return }
        pausedRemaining = remaining(at: now)
        endDate = nil
    }

    public mutating func resume(now: Date = Date()) {
        guard let left = pausedRemaining else { return }
        pausedRemaining = nil
        endDate = now.addingTimeInterval(left)
    }

    public mutating func add(minutes: Double, now: Date = Date()) {
        let extra = minutes * 60
        total += extra
        if let left = pausedRemaining { pausedRemaining = left + extra } else { endDate = endDate?.addingTimeInterval(extra) }
    }
}

public enum Clock {
    /// 4:05, 1:02:03. Rounds up so a fresh 25 minute timer reads 25:00.
    public static func countdown(_ seconds: TimeInterval) -> String { format(Int(seconds.rounded(.up))) }

    public static func position(_ seconds: TimeInterval) -> String { format(Int(seconds)) }

    private static func format(_ value: Int) -> String {
        let s = max(0, value)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "now", "in 12 min", "in 3 h", for upcoming events.
    public static func until(_ date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 || hours >= 6 ? "in \(hours) h" : "in \(hours) h \(rest) min"
    }
}
