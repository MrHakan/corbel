import Foundation

/// What has to be kept from sleeping, and why.
public struct AwakePlan: Equatable, Sendable {
    /// Nobody is there to plug it in when the lid is closed or an agent is at work, so this much stays in the battery.
    public static let reserve = 10

    /// The screen stays on.
    public var display: Bool
    /// The Mac stays on, the screen may go to sleep.
    public var system: Bool
    /// Closing the lid changes nothing.
    public var lid: Bool

    public init(isOn: Bool, agentsWork: Bool, nonStop: Bool, percent: Int?, isPluggedIn: Bool, isOverheating: Bool) {
        let hasPower = isPluggedIn || (percent ?? 100) > Self.reserve
        display = isOn
        system = isOn || (agentsWork && hasPower)
        lid = nonStop && system && hasPower && !isOverheating
    }
}

/// Coding agents that run on this Mac.
public enum Agent: String, CaseIterable, Sendable {
    case hermes, claude, codex, antigravity

    public var name: String {
        switch self {
        case .hermes: "Hermes"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    /// Below the home folder: where it keeps writing its conversation down while it works. Hermes says how busy it is.
    public var folder: String? {
        switch self {
        case .hermes: nil
        case .claude: ".claude/projects"
        case .codex: ".codex/sessions"
        case .antigravity: ".gemini/antigravity-cli/brain"
        }
    }
}

public struct AgentActivity: Sendable {
    /// Agents go quiet while a long build runs. In real sessions one pause in about 2,400 was longer than this.
    public static let patience: TimeInterval = 10 * 60

    private var seen: [Agent: Date] = [:]

    public init() {}

    public mutating func wrote(_ agent: Agent, at date: Date) { seen[agent] = date }

    public func working(at now: Date, hermes: Bool) -> [Agent] {
        Agent.allCases.filter { $0 == .hermes ? hermes : seen[$0].map { now.timeIntervalSince($0) < Self.patience } ?? false }
    }
}

public enum HermesGateway {
    /// Written every minute while it runs. Older than this and nobody is there.
    static let staleAfter: TimeInterval = 150

    /// From `gateway_state.json`.
    public static func isWorking(_ data: Data, now: Date, isAlive: (Int32) -> Bool) -> Bool {
        guard let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = state["pid"] as? Int, let pid = Int32(exactly: pid), pid > 0, isAlive(pid),
              let stamp = state["updated_at"] as? String,
              let updated = ISO8601DateFormatter().date(from: stamp.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)),
              abs(now.timeIntervalSince(updated)) < staleAfter else { return false }
        if let agents = state["active_agents"] as? Int, agents > 0 { return true }
        return switch state["active_work"] {
        case let list as [Any]: !list.isEmpty
        case let map as [String: Any]: !map.isEmpty
        case let count as Int: count > 0
        default: false
        }
    }
}
