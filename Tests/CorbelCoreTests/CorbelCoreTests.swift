import CoreGraphics
import Foundation
import Testing
@testable import CorbelCore

private func line(_ json: String) -> Data { Data(json.utf8) }

@Suite struct NowPlayingTests {
    @Test func mergesDiffsAndDropsNullKeys() {
        var decoder = NowPlayingDecoder()
        let accepted = decoder.consume(line(#"{"type":"data","diff":false,"payload":{"title":"A","artist":"B","playing":true,"durationMicros":200000000,"elapsedTimeMicros":10000000,"timestampEpochMicros":1000000000000,"bundleIdentifier":"com.apple.WebKit.GPU","parentApplicationBundleIdentifier":"com.apple.Safari"}}"#))
        #expect(accepted)
        #expect(decoder.current?.duration == 200)
        #expect(decoder.current?.bundleID == "com.apple.Safari")
        decoder.consume(line(#"{"type":"data","diff":true,"payload":{"playing":false,"artist":null}}"#))
        #expect(decoder.current?.title == "A")
        #expect(decoder.current?.artist == "")
        #expect(decoder.current?.isPlaying == false)
        decoder.consume(line(#"{"type":"data","diff":false,"payload":{}}"#))
        #expect(decoder.current == nil)
    }

    @Test func ignoresNoise() {
        var decoder = NowPlayingDecoder()
        let noise = decoder.consume(line("warning: something"))
        let other = decoder.consume(line(#"{"type":"other","payload":{"title":"x"}}"#))
        #expect(!noise && !other)
        #expect(decoder.current == nil)
    }

    @Test func positionAdvancesOnlyWhilePlayingAndStopsAtTheEnd() {
        let start = Date(timeIntervalSince1970: 1000)
        var song = NowPlaying(title: "A", isPlaying: true, duration: 100, elapsed: 90, timestamp: start)
        #expect(song.position(at: start.addingTimeInterval(5)) == 95)
        #expect(song.position(at: start.addingTimeInterval(60)) == 100)
        song.isPlaying = false
        #expect(song.position(at: start.addingTimeInterval(60)) == 90)
    }

    @Test func linesSurviveAnyChunking() {
        var buffer = LineBuffer()
        let parts = ["ab", "c\n\nde\nf", "\n"].map { chunk in
            buffer.append(Data(chunk.utf8)).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(parts == [[], ["abc", "de"], ["f"]])
    }
}

@Suite struct LayoutTests {
    let notch = NotchMetrics.measure(screenWidth: 1728, safeTop: 32, left: CGRect(x: 0, y: 1085, width: 771.5, height: 32),
                                     right: CGRect(x: 956.5, y: 1085, width: 771.5, height: 32), menuBarHeight: 33)
    let plain = NotchMetrics.measure(screenWidth: 1920, safeTop: 0, left: nil, right: nil, menuBarHeight: 24)

    @Test func measuresTheCamera() {
        #expect(notch == NotchMetrics(width: 186, height: 32, hasNotch: true))
        #expect(!plain.hasNotch)
    }

    @Test func idleHidesBehindTheNotch() {
        let idle = IslandLayout(phase: .idle, metrics: notch)
        #expect(idle.size == CGSize(width: 186, height: 32))
        #expect(idle.flare == 0)
        #expect(IslandLayout(phase: .idle, metrics: plain).size.height < 10)
    }

    @Test(arguments: [IslandPhase.idle, .compact(wing: 41), .level, .notice, .expanded])
    func widthsStayEvenSoTheIslandNeverShifts(phase: IslandPhase) {
        for metrics in [notch, plain] {
            for hovering in [false, true] {
                let layout = IslandLayout(phase: phase, metrics: metrics, hovering: hovering)
                #expect(layout.size.width.truncatingRemainder(dividingBy: 2) == 0)
                #expect(layout.radius <= layout.size.height)
            }
        }
    }
}

@Suite struct ClipTests {
    @Test func classifies() {
        #expect(Clip.classify(" https://example.com/a ") == .link(URL(string: "https://example.com/a")!))
        #expect(Clip.classify("#0af") == .color(hex: "#00AAFF"))
        #expect(Clip.classify("see https://example.com") == .text("see https://example.com"))
        #expect(Clip.classify("  \n") == nil)
        #expect(Clip.classify("#hashtag") == .text("#hashtag"))
        #expect(Clip.classify("file:///etc/passwd") == .text("file:///etc/passwd"))
    }

    @Test func neverRecordsSecrets() {
        #expect(!ClipHistory.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceBundleID: nil))
        #expect(!ClipHistory.shouldRecord(types: ["public.utf8-plain-text"], sourceBundleID: "com.bitwarden.desktop"))
        #expect(ClipHistory.shouldRecord(types: ["public.utf8-plain-text"], sourceBundleID: "com.apple.Safari"))
    }

    @Test func dedupesKeepsPinsAndRespectsLimit() {
        var history = ClipHistory(limit: 3)
        history.record(Clip(content: .text("keep")))
        history.togglePin(history.clips[0].id)
        for text in ["a", "b", "c", "a"] { history.record(Clip(content: .text(text))) }
        #expect(history.clips.map(\.searchText) == ["a", "c", "keep"])
        #expect(history.matching("").first?.searchText == "keep")
        history.record(Clip(content: .text("keep")))
        #expect(history.clips[0].isPinned)
        history.clearUnpinned()
        #expect(history.clips.count == 1)
    }

    @Test func picturesAreAlsoBoundedByTheirSize() {
        var history = ClipHistory(limit: 60, imageBytes: 100)
        let picture = { (id: UInt8, size: Int) in Clip(content: .image(Data(repeating: id, count: size))) }
        let sizes = { history.clips.map { if case .image(let data) = $0.content { data.count } else { 0 } } }
        history.record(picture(1, 41))
        history.togglePin(history.clips[0].id)
        history.record(Clip(content: .text("text")))
        for id in 2...5 { history.record(picture(UInt8(id), 25)) }
        // The oldest pictures went; the pinned one and the text are still there.
        #expect(sizes() == [25, 25, 0, 41])
        // Too big on its own, but it is what was just copied.
        history.record(picture(9, 500))
        #expect(sizes() == [500, 0, 41])
        history.record(picture(10, 10))
        #expect(sizes() == [10, 0, 41])
    }

    @Test func searchNeedsEveryWord() {
        var history = ClipHistory()
        history.record(Clip(content: .text("Quarterly report draft")))
        history.record(Clip(content: .text("Report card")))
        #expect(history.matching("report quarterly").count == 1)
        #expect(history.matching("REPORT").count == 2)
    }
}

@Suite struct TimerTests {
    let t0 = Date(timeIntervalSince1970: 0)

    @Test func pausesResumesAndExtends() {
        var timer = Countdown(minutes: 10, now: t0)
        #expect(timer.remaining(at: t0.addingTimeInterval(60)) == 540)
        timer.pause(now: t0.addingTimeInterval(60))
        #expect(timer.remaining(at: t0.addingTimeInterval(5000)) == 540)
        timer.resume(now: t0.addingTimeInterval(5000))
        #expect(timer.remaining(at: t0.addingTimeInterval(5060)) == 480)
        timer.add(minutes: 5, now: t0.addingTimeInterval(5060))
        #expect(timer.remaining(at: t0.addingTimeInterval(5060)) == 780)
        #expect(timer.remaining(at: t0.addingTimeInterval(99999)) == 0)
    }

    @Test func formats() {
        #expect(Clock.countdown(1499.2) == "25:00")
        #expect(Clock.position(3723) == "1:02:03")
        #expect(Clock.until(t0.addingTimeInterval(61), now: t0) == "in 2 min")
        #expect(Clock.until(t0.addingTimeInterval(5400), now: t0) == "in 1 h 30 min")
        #expect(Clock.until(t0, now: t0) == "now")
    }
}

@Suite struct ServiceParsingTests {
    @Test func findsMeetingLinks() {
        #expect(Meetings.link(in: [nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=x now"])?.host() == "us02web.zoom.us")
        #expect(Meetings.link(in: ["https://example.com/zoom.us"]) == nil)
        #expect(Meetings.link(in: ["https://notzoom.us/j/1"]) == nil)
    }

    @Test func parsesOpenMeteo() throws {
        let w = try OpenMeteo.weather(from: line(#"{"current":{"time":"x","temperature_2m":9.4,"weather_code":61,"is_day":0},"daily":{"time":["x"],"temperature_2m_max":[12.1],"temperature_2m_min":[6.0]}}"#))
        #expect(w.summary == "Rain" && w.high == 12.1 && !w.isDay)
        #expect(try OpenMeteo.places(from: line(#"{"generationtime_ms":0.5}"#)).isEmpty)
        #expect(OpenMeteo.searchURL("São Paulo")?.absoluteString.contains("S%C3%A3o%20Paulo") == true)
    }

    @Test func tintFollowsTheCoverAndStaysLegible() {
        let navy = Palette.tint(rgba: Array(repeating: [10, 20, 90, 255] as [UInt8], count: 64).flatMap { $0 })
        #expect(navy.blue > navy.red && navy.luminance >= 0.47)
        let grey = Palette.tint(rgba: Array(repeating: [90, 90, 92, 255] as [UInt8], count: 64).flatMap { $0 })
        #expect(abs(grey.red - grey.blue) < 0.05)
        #expect(Palette.tint(rgba: []).luminance > 0.8)
    }

    @Test func shelfNames() {
        let taken: Set = ["a.zip", "a 2.zip"]
        #expect(ShelfNames.unique("a.zip", isTaken: taken.contains) == "a 3.zip")
        #expect(ShelfNames.fromText("Notes: 1/2\nmore", ext: "txt") == "Notes- 1-2.txt")
        #expect(ShelfNames.fromText("  ", ext: "txt") == "Snippet.txt")
        #expect(!ShelfNames.fromText("../../etc", ext: "txt").contains("/"))
    }
}

@Suite struct ConversionTests {
    let png = FileFormat(id: "png", category: "image", targets: ["bmp", "jpg", "pdf", "webp", "mp4"])
    let jpg = FileFormat(id: "jpg", category: "image", targets: ["bmp", "pdf", "png", "webp"])
    let docx = FileFormat(id: "docx", category: "document", targets: ["pdf", "txt", "png"])

    @Test func offersTheUsualFormatsFirst() {
        #expect(Formats.suggestions([png], limit: 3) == ["jpg", "webp", "pdf"])
        #expect(Formats.suggestions([png], limit: 9) == ["jpg", "webp", "pdf", "bmp", "mp4"])
        #expect(Formats.suggestions([], limit: 3).isEmpty)
    }

    @Test func mixedFilesOfferWhatFitsAll() {
        #expect(Set(Formats.common([png, jpg])) == ["bmp", "pdf", "webp", "jpg", "png"])
        #expect(Formats.common([png]).contains("png") == false)
        #expect(Set(Formats.common([jpg, docx])) == ["pdf", "png"])
    }

    @Test func progressSurvivesSplitLinesAndAveragesFiles() {
        var progress = ConversionProgress(files: 2)
        progress.consume(line(#"{"event":"progress","source":"/a","frac"#))
        #expect(progress.fraction == 0)
        progress.consume(line("tion\":0.5}\nnot json\n"))
        #expect(progress.fraction == 0.25)
        progress.consume(line("{\"event\":\"file\",\"source\":\"/a\",\"state\":\"done\"}\n"))
        #expect(progress.fraction == 0.5)
    }
}

@Suite struct HiddenPointerTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let notch = NotchMetrics(width: 186, height: 32, hasNotch: true)

    @Test func aPointerBehindTheCameraComesOutBelowIt() {
        #expect(notch.wayOut(from: CGPoint(x: 700, y: 981), screen: screen) == CGPoint(x: 700, y: 950))
        #expect(notch.wayOut(from: CGPoint(x: 756, y: 955), screen: screen) == CGPoint(x: 756, y: 950))
        // Where it comes out it is visible, so it isn't moved again.
        #expect(notch.wayOut(from: CGPoint(x: 700, y: 950), screen: screen) == nil)
    }

    /// Pushing against the camera has to hold the pointer still, not make it hop up and down.
    @Test(arguments: [0.25, 1, 3, 9]) func pushingUpKeepsThePointerOnOneLine(step: CGFloat) {
        var pointer = CGPoint(x: 700, y: 950)
        for _ in 0..<50 {
            pointer = CGPoint(x: pointer.x + 1, y: pointer.y + step)
            pointer = notch.wayOut(from: pointer, screen: screen) ?? pointer
            #expect(pointer.y == 950)
        }
    }

    @Test func theEdgeIsTheSameWithTheOriginAtTheTop() {
        let edge = CameraEdge(metrics: notch, screen: screen, primaryTop: 982)
        #expect(edge.wayOut(from: CGPoint(x: 700, y: 1)) == CGPoint(x: 700, y: 32))
        #expect(edge.wayOut(from: CGPoint(x: 700, y: 32)) == nil)
        // The display with the camera sits below and to the left of a taller primary one.
        let beside = CameraEdge(metrics: notch, screen: CGRect(x: -1512, y: -200, width: 1512, height: 982), primaryTop: 1440)
        #expect(beside.wayOut(from: CGPoint(x: -756, y: 660)) == CGPoint(x: -756, y: 690))
        #expect(beside.isNear(CGPoint(x: -756, y: 740)))
        #expect(!beside.isNear(CGPoint(x: -756, y: 600)))
        #expect(!beside.isNear(CGPoint(x: -500, y: 740)))
    }

    @Test func aVisiblePointerIsLeftAlone() {
        #expect(notch.wayOut(from: CGPoint(x: 600, y: 981), screen: screen) == nil)
        #expect(notch.wayOut(from: CGPoint(x: 756, y: 900), screen: screen) == nil)
        #expect(NotchMetrics(width: 186, height: 32, hasNotch: false).wayOut(from: CGPoint(x: 756, y: 981), screen: screen) == nil)
    }
}

@Suite struct BatteryTests {
    private func step(_ guardian: inout HeatGuard, _ temperature: Double?, percent: Int = 60, pluggedIn: Bool = true, charging: Bool = true) -> Bool {
        guardian.update(temperature: temperature, limit: 35, percent: percent, isPluggedIn: pluggedIn, isCharging: charging)
        return guardian.isPaused
    }

    @Test func chargingWaitsUntilTheBatteryIsCool() {
        var guardian = HeatGuard()
        let steps = [(34.9, true), (35.0, true), (33.0, false), (32.1, false), (32.0, false), (34.0, true)].map { step(&guardian, $0.0, charging: $0.1) }
        #expect(steps == [false, true, true, true, false, false])
    }

    @Test func nothingIsHeldBackWithoutAReason() {
        var guardian = HeatGuard()
        // Hot, but at the charge limit: there is nothing to pause.
        let atLimit = step(&guardian, 40, charging: false)
        let empty = step(&guardian, 40, percent: 19)
        #expect(!atLimit && !empty)
        let hot = step(&guardian, 40), blind = step(&guardian, nil)
        #expect(hot && !blind)
        let again = step(&guardian, 40), unplugged = step(&guardian, 40, pluggedIn: false)
        #expect(again && !unplugged)
    }

    @Test(arguments: ["99%", "%99", "99 %"]) func readsHealthInAnyRegion(_ text: String) {
        let report = BatteryReport.parse(line(#"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_cycle_count":29,"sppower_battery_health_maximum_capacity":"\#(text)"}}]}"#))
        #expect(report.health == 99 && report.cycles == 29)
        let nothing = BatteryReport.parse(line("{}"))
        #expect(nothing.health == nil && nothing.cycles == nil)
    }
}

@Suite struct ChargeHoldTests {
    private final class Store: ChargeStore {
        var target: ChargeTarget?, saved: SavedTarget?, ignoresWrites = false
        init(_ state: Int, _ limit: Int) { target = ChargeTarget(state: state, limit: limit) }
        func read() -> ChargeTarget? { target }
        func write(_ new: ChargeTarget) { if !ignoresWrites { target = new } }
        func setEnabled(_ isOn: Bool) -> Bool { target = ChargeTarget(state: isOn ? 1 : 0, limit: 80); return true }
    }

    @Test func holdsAtTheCurrentChargeAndPutsTheLimitBack() {
        let store = Store(1, 80), charge = ChargeHold(store: store)
        let first = charge.hold(percent: 71), again = charge.hold(percent: 72)
        #expect(first?.held == 71 && first?.limit == 80 && again?.held == 71)
        #expect(store.target == ChargeTarget(state: 1, limit: 71))
        // A helper that crashed or lost power starts over with what it wrote down.
        ChargeHold(store: store).restore()
        #expect(store.target == ChargeTarget(state: 1, limit: 80) && store.saved == nil)
    }

    @Test func aLimitThatWasOffIsOffAgain() {
        let store = Store(0, 100), charge = ChargeHold(store: store)
        #expect(charge.hold(percent: 100)?.held == 99 && store.target == ChargeTarget(state: 1, limit: 99))
        charge.restore()
        #expect(store.target?.state == 0)
    }

    @Test func aLimitPickedInTheMeantimeStays() {
        let store = Store(1, 80), charge = ChargeHold(store: store)
        _ = charge.hold(percent: 60)
        store.target = ChargeTarget(state: 1, limit: 90)
        charge.restore()
        #expect(store.target == ChargeTarget(state: 1, limit: 90) && store.saved == nil)
    }

    @Test func leavesEverythingAloneOtherwise() {
        for (state, limit, percent) in [(2, 80, 60), (1, 80, 19), (1, 80, 0)] {
            let store = Store(state, limit)
            #expect(ChargeHold(store: store).hold(percent: percent) == nil)
            #expect(store.target == ChargeTarget(state: state, limit: limit) && store.saved == nil)
        }
        let full = Store(1, 80)
        #expect(ChargeHold(store: full).hold(percent: 80)?.held == 80 && full.saved == nil)
        let unknown = Store(1, 80)
        unknown.target = nil
        #expect(ChargeHold(store: unknown).hold(percent: 60) == nil)
        let stubborn = Store(1, 80)
        stubborn.ignoresWrites = true
        #expect(ChargeHold(store: stubborn).hold(percent: 60) == nil && stubborn.saved == nil)
    }
}

@Suite struct AwakeTests {
    private func plan(on: Bool = false, agents: Bool = false, nonStop: Bool = false, percent: Int? = 60, plugged: Bool = false, hot: Bool = false) -> [Bool] {
        let plan = AwakePlan(isOn: on, agentsWork: agents, nonStop: nonStop, percent: percent, isPluggedIn: plugged, isOverheating: hot)
        return [plan.display, plan.system, plan.lid]
    }

    @Test func plans() {
        #expect(plan() == [false, false, false])
        #expect(plan(on: true) == [true, true, false])
        // Agents don't need the screen.
        #expect(plan(agents: true) == [false, true, false])
        #expect(plan(agents: true, nonStop: true) == [false, true, true])
        #expect(plan(on: true, nonStop: true) == [true, true, true])
        // Nothing to keep going, so the lid does what it always does.
        #expect(plan(nonStop: true) == [false, false, false])
    }

    @Test func givesUpBeforeTheBatteryIsEmptyOrTheMacTooHot() {
        #expect(plan(agents: true, nonStop: true, percent: 10) == [false, false, false])
        #expect(plan(on: true, nonStop: true, percent: 10) == [true, true, false])
        #expect(plan(agents: true, nonStop: true, percent: 10, plugged: true) == [false, true, true])
        #expect(plan(agents: true, nonStop: true, percent: nil) == [false, true, true])
        #expect(plan(on: true, nonStop: true, plugged: true, hot: true) == [true, true, false])
    }

    @Test func agentsCountUntilTheyHaveBeenQuietForAWhile() {
        let now = Date()
        var activity = AgentActivity()
        #expect(activity.working(at: now, hermes: false).isEmpty)
        activity.wrote(.codex, at: now)
        #expect(activity.working(at: now.addingTimeInterval(599), hermes: true) == [.hermes, .codex])
        #expect(activity.working(at: now.addingTimeInterval(601), hermes: false).isEmpty)
    }

    @Test func hermesGateway() {
        let now = ISO8601DateFormatter().date(from: "2026-12-26T14:17:00Z")!
        func works(_ json: String, alive: Bool = true) -> Bool { HermesGateway.isWorking(Data(json.utf8), now: now) { _ in alive } }
        let busy = #"{"pid": 7, "active_agents": 3, "active_work": null, "updated_at": "2026-12-26T14:16:49.773533+00:00"}"#
        #expect(works(busy) && !works(busy, alive: false))
        #expect(!works(busy.replacingOccurrences(of: ": 3", with: ": 0")))
        #expect(!works(busy.replacingOccurrences(of: "14:16", with: "14:12")))
        #expect(works(#"{"pid": 7, "active_agents": 0, "active_work": [{"kind": "cron"}], "updated_at": "2026-12-26T14:16:49+00:00"}"#))
        #expect(!works("{}") && !works("not json"))
    }

    @Test func screenGoesDarkOnTheWayDown() {
        var dimmer = LidDimmer(angle: 45)
        var seen: [Bool] = []
        for lid in [104, 45, 44, nil, 47, 49, 50, 3, 0, 60] as [Int?] {
            dimmer.update(lid: lid)
            seen.append(dimmer.isDark)
        }
        #expect(seen == [false, false, true, true, true, true, false, true, true, false])
    }
}
