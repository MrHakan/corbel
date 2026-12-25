import Foundation

/// Decides when charging should wait because the battery is hot. Heat while charging is what ages a battery fastest.
public struct HeatGuard: Equatable, Sendable {
    /// Charging goes on this many degrees below the limit, so it doesn't switch back and forth.
    public static let margin = 3.0
    /// An almost empty battery is charged no matter what.
    public static let reserve = 20

    public private(set) var isPaused = false

    public init() {}

    /// Temperatures in °C. Without a reading nothing is held back.
    public mutating func update(temperature: Double?, limit: Double, percent: Int, isPluggedIn: Bool, isCharging: Bool) {
        guard isPluggedIn, percent >= Self.reserve, let temperature else { return isPaused = false }
        if isPaused { isPaused = temperature > limit - Self.margin } else { isPaused = isCharging && temperature >= limit }
    }

    public mutating func reset() { isPaused = false }
}

public enum BatteryReport {
    /// From `system_profiler SPPowerDataType -json`. The percentage is written the way the region does: "99%", "%99", "99 %".
    public static func parse(_ data: Data) -> (health: Int?, cycles: Int?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPPowerDataType"] as? [[String: Any]],
              let info = sections.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first else { return (nil, nil) }
        let health = (info["sppower_battery_health_maximum_capacity"] as? String).flatMap { Int($0.filter(\.isNumber)) }
        return (health.flatMap { (1...100).contains($0) ? $0 : nil }, info["sppower_battery_cycle_count"] as? Int)
    }
}
