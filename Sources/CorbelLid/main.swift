import CorbelCore
import Foundation

// Runs only while Corbel keeps the Mac on with the lid closed. Turning lid sleep off would outlast a crash, and a Mac that
// never sleeps in a bag is bad news. So this small process does it, and undoes everything as soon as Corbel is gone.
//
//   CorbelLid <angle>    A new angle on standard input replaces the old one. The end of the input is the end of the job.

final class LidKeeper {
    private var dimmer: LidDimmer
    private let sensor = LidSensor()
    private var timer: DispatchSourceTimer?
    /// The brightness to go back to while the screen is dark.
    private var saved: Double?
    private var holdsLid = true

    init(angle: Int) { dimmer = LidDimmer(angle: angle) }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(50))
        timer.setEventHandler { [self] in check() }
        timer.resume()
        self.timer = timer
    }

    func use(angle: Int) { dimmer.angle = angle }

    private func check() {
        // Every time, because macOS sets it back when an external display goes away.
        Clamshell.setSleeps(false)
        dimmer.update(lid: sensor?.read())
        dimmer.isDark ? darken() : brighten()
    }

    private func darken() {
        guard saved == nil, let now = Brightness.read(), now > 0 else { return }
        saved = now
        for step in (0..<12).reversed() {
            Brightness.write(now * Double(step) / 12)
            usleep(22_000)
        }
    }

    private func brighten() {
        // The display takes a moment to come back after the lid opens: try again until it is there.
        guard let saved, let now = Brightness.read() else { return }
        // Not dark any more: somebody pressed the key, and that counts.
        if now > 0.01 || Brightness.write(saved) { self.saved = nil }
    }

    func stop() {
        timer?.cancel()
        finish()
    }

    private func finish() {
        // Closed lid: the brightness can only go back once it is open again.
        brighten()
        // macOS needs the switch itself for a closed Mac on an external display, so that has to be gone first.
        if holdsLid, !Clamshell.hasExternalDisplay {
            Clamshell.setSleeps(true)
            holdsLid = false
        }
        if saved == nil, !holdsLid { exit(0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in finish() }
    }
}

let keeper = LidKeeper(angle: CommandLine.arguments.dropFirst().first.flatMap(Int.init) ?? 45)
let signals = [SIGTERM, SIGINT, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { keeper.stop() }
    source.resume()
    return source
}
Thread.detachNewThread {
    while let line = readLine() {
        if let angle = Int(line) { DispatchQueue.main.async { keeper.use(angle: angle) } }
    }
    DispatchQueue.main.async { keeper.stop() }
}
keeper.start()
dispatchMain()
