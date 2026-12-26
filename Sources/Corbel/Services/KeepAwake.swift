import AppKit
import CorbelCore
import IOKit.pwr_mgt
import Observation

/// Keeps the Mac on: because somebody said so, or for as long as a coding agent is at work. Uses regular power assertions,
/// visible in `pmset -g assertions`; only the closed lid needs more, see `LidGuard`.
@MainActor @Observable
final class KeepAwake {
    struct Options: Equatable {
        var followsAgents = false
        /// Also with the lid closed.
        var nonStop = false
        /// The screen goes dark below this.
        var angle = 45
    }

    /// Turned on by hand.
    private(set) var isOn = false
    private(set) var until: Date?
    /// At work right now. Empty unless somebody asked to follow them.
    private(set) var agents: [Agent] = []
    private(set) var options = Options()
    /// Closing the lid changes nothing right now.
    private(set) var holdsLid = false
    /// nil on a Mac that has no lid, or no sensor in it.
    private(set) var lidAngle: Int?

    var isAwake: Bool { isOn || !agents.isEmpty }
    var hasLid: Bool { isPreview || lidExists }
    var hasSensor: Bool { isPreview || sensor != nil }

    /// Non-stop is over as soon as nothing is left that could keep the Mac on.
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored private var forLid = false
    @ObservationIgnored private var plan = AwakePlan(isOn: false, agentsWork: false, nonStop: false, percent: nil, isPluggedIn: true, isOverheating: false)
    @ObservationIgnored private var display = IOPMAssertionID(0)
    @ObservationIgnored private var system = IOPMAssertionID(0)
    @ObservationIgnored private var end: DispatchWorkItem?
    @ObservationIgnored private var power: PowerService.State?
    @ObservationIgnored private var heat: NSObjectProtocol?
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private lazy var sensor = LidSensor()
    @ObservationIgnored private lazy var watch = AgentWatch()
    @ObservationIgnored private lazy var lid: LidGuarding = LidGuard()

    @ObservationIgnored private let lidExists: Bool

    init(lid: LidGuarding? = nil, watch: AgentWatch? = nil, hasLid: Bool = Clamshell.isClosed != nil) {
        lidExists = hasLid
        if let lid { self.lid = lid }
        if let watch { self.watch = watch }
    }

    // MARK: By hand

    func toggle() { isOn ? stop() : start() }

    /// `forLid`: only turned on so that non-stop has something to keep going, and off again with it.
    func start(minutes: Double? = nil, forLid: Bool = false) {
        end?.cancel()
        (isOn, until, self.forLid) = (true, nil, forLid)
        if let minutes {
            until = Date().addingTimeInterval(minutes * 60)
            let work = DispatchWorkItem { [weak self] in self?.stop() }
            end = work
            DispatchQueue.main.asyncAfter(wallDeadline: .now() + minutes * 60, execute: work)
        }
        update()
    }

    func stop() {
        end?.cancel()
        (isOn, until, forLid) = (false, nil, false)
        update()
        if !options.followsAgents, options.nonStop { onEnd() }
    }

    // MARK: Settings

    func apply(_ options: Options) {
        guard options != self.options, !isPreview else { return }
        let old = self.options
        self.options = options
        if options.followsAgents != old.followsAgents { options.followsAgents ? follow() : unfollow() }
        if !options.nonStop, forLid { return stop() }
        if options.nonStop, !isOn, !options.followsAgents {
            guard old.nonStop else { return start(forLid: true) }
            onEnd()
        }
        update()
    }

    func powerChanged(_ state: PowerService.State?) {
        power = state
        update()
    }

    func quit() {
        watch.stop()
        lid.release()
        assert(false, kIOPMAssertionTypePreventUserIdleDisplaySleep, &display)
        assert(false, kIOPMAssertionTypePreventUserIdleSystemSleep, &system)
    }

    func readLid() { if !isPreview { lidAngle = sensor?.read() } }

    private func follow() {
        watch.onChange = { [weak self] agents in
            self?.agents = agents
            self?.update()
        }
        watch.start()
    }

    private func unfollow() {
        watch.stop()
        agents = []
    }

    // MARK: Doing it

    private func update() {
        guard !isPreview else { return }
        if heat == nil, options.nonStop {
            heat = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        plan = AwakePlan(isOn: isOn, agentsWork: !agents.isEmpty, nonStop: options.nonStop, percent: power?.percent,
                         isPluggedIn: power?.isPluggedIn ?? true, isOverheating: ProcessInfo.processInfo.thermalState == .critical)
        assert(plan.display, kIOPMAssertionTypePreventUserIdleDisplaySleep, &display)
        assert(plan.system, kIOPMAssertionTypePreventUserIdleSystemSleep, &system)
        holdsLid = plan.lid && hasLid
        holdsLid ? lid.hold(angle: options.angle) : lid.release()
    }

    private func assert(_ isOn: Bool, _ type: String, _ id: inout IOPMAssertionID) {
        guard isOn != (id != 0) else { return }
        if isOn {
            IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Corbel: Keep Awake" as CFString, &id)
        } else {
            IOPMAssertionRelease(id)
            id = 0
        }
    }

    func preview(_ options: Options, isOn: Bool = false, agents: [Agent] = [], lidAngle: Int? = 104) {
        isPreview = true
        (self.options, self.isOn, self.agents, self.lidAngle) = (options, isOn, agents, lidAngle)
        holdsLid = options.nonStop && isAwake
    }
}

extension KeepAwake {
    /// In a few words, for the island.
    var summary: String {
        if let until { return "Until \(until.formatted(date: .omitted, time: .shortened))" }
        if isOn { return options.nonStop ? "Lid open or closed" : "Until you turn it off" }
        if let first = agents.first { return agents.count == 1 ? "\(first.name) is working" : "\(agents.count) agents are working" }
        return options.followsAgents ? "Waits for an agent" : "Sleeps as usual"
    }
}
