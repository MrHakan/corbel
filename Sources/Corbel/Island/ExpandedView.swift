import CorbelCore
import SwiftUI

struct ExpandedView: View {
    let model: AppModel
    @Bindable var presenter: IslandPresenter

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: max(presenter.metrics.height, 32))
            Group {
                switch presenter.tab {
                case .home: HomeTab(model: model)
                case .shelf: ShelfTab(shelf: model.shelf, presenter: presenter)
                case .clipboard: ClipboardTab(clipboard: model.clipboard, presenter: presenter)
                case .tools: ToolsTab(model: model)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(height: IslandLayout.expandedBody)
            .transition(.opacity.animation(.easeOut(duration: 0.14)))
            .id(presenter.tab)
        }
        .padding(.horizontal, 16)
        .foregroundStyle(Ink.primary)
        .onExitCommand { presenter.close() }
    }

    /// Everything sits left or right of the camera; the middle stays empty.
    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(model.tabs) { tab in
                    Button { presenter.tab = tab } label: {
                        Image(systemName: tab.symbol).font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(IconButton(size: 26, isOn: presenter.tab == tab))
                    .overlay(alignment: .topTrailing) {
                        if tab == .shelf, !model.shelf.items.isEmpty, presenter.tab != .shelf {
                            Circle().fill(model.accent).frame(width: 5, height: 5).offset(x: -3, y: 4)
                        }
                    }
                    .help(tab.title)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(presenter.tab == tab ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: presenter.metrics.hasNotch ? presenter.metrics.width : 0)
            HStack(spacing: 10) {
                if let weather = model.weather.current {
                    Label("\(Int(weather.temperature.rounded()))°", systemImage: weather.symbol)
                        .symbolRenderingMode(.multicolor)
                        .help("\(weather.summary) in \(model.weather.place?.name ?? "")")
                }
                if let power = model.power.state {
                    Label("\(power.percent)%", systemImage: model.battery.isPaused ? "thermometer.high" : PowerService.symbol(power))
                        .help(model.battery.isPaused ? "Charging waits until the battery is cooler" : "")
                }
                HStack(spacing: 2) {
                    quick("Keep awake", model.awake.isAwake ? "cup.and.saucer.fill" : "cup.and.saucer", isOn: model.awake.isAwake, help: "Keep awake: \(model.awake.summary)") {
                        model.awake.toggle()
                    }
                    if model.awake.hasLid {
                        quick("Non-stop", "infinity", isOn: model.prefs.nonStop, help: "Non-stop: stays on with the lid closed") { model.prefs.nonStop.toggle() }
                    }
                    Button { presenter.close(); model.openSettings() } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(IconButton(size: 26))
                    .help("Settings")
                    .accessibilityLabel("Settings")
                }
            }
            .labelStyle(TightLabel())
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Ink.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// On every tab, one press away.
    private func quick(_ label: String, _ symbol: String, isOn: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IconButton(size: 26, isOn: isOn, tint: isOn ? model.accent : Ink.primary))
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

// MARK: Home

struct HomeTab: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            if model.prefs.music, let song = model.media.song {
                PlayerView(model: model, song: song)
            } else {
                TodayView()
            }
            VStack(spacing: 8) {
                ForEach(glances.prefix(2), id: \.self) { glance($0) }
            }
            .frame(width: 224)
        }
    }

    private enum Glance { case timer, event, weather, focus, awake }

    /// The two most useful things right now; quick actions fill whatever is left.
    private var glances: [Glance] {
        var list: [Glance] = []
        if model.timer != nil { list.append(.timer) }
        if model.calendar.events.first != nil { list.append(.event) }
        if model.weather.current != nil { list.append(.weather) }
        if model.timer == nil { list.append(.focus) }
        list.append(.awake)
        return list
    }

    @ViewBuilder private func glance(_ kind: Glance) -> some View {
        switch kind {
        case .timer:
            if let timer = model.timer {
                GlanceRow(title: timer.isPaused ? "Paused" : "Focus", isOn: !timer.isPaused, hint: timer.isPaused ? "Resumes the timer" : "Pauses the timer") {
                    model.toggleTimer()
                } detail: { TimerText(timer: timer) } icon: {
                    TimerRing(timer: timer, tint: model.accent, width: 3).frame(width: 26, height: 26)
                } trailing: {
                    Image(systemName: timer.isPaused ? "play.fill" : "pause.fill").contentTransition(.symbolEffect(.replace))
                }
            }
        case .event:
            if let event = model.calendar.events.first {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    GlanceRow(title: event.title, hint: "Joins the meeting", action: event.meeting.map { link in { NSWorkspace.shared.open(link) } }) {
                        Text("\(Clock.until(event.start, now: context.date)) · \(event.start.formatted(date: .omitted, time: .shortened))")
                    } icon: {
                        Capsule().fill(event.color).frame(width: 4, height: 30)
                    } trailing: {
                        if event.meeting != nil { Pill("Join") }
                    }
                }
            }
        case .weather:
            if let weather = model.weather.current {
                GlanceRow(title: "\(Int(weather.temperature.rounded()))° \(weather.summary)") {
                    Text("\(model.weather.place?.name ?? "") · \(Int(weather.high.rounded()))° / \(Int(weather.low.rounded()))°")
                } icon: {
                    Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 19))
                } trailing: { EmptyView() }
            }
        case .focus:
            GlanceRow(title: "Focus", hint: "Starts the timer") { model.startTimer(minutes: 25) } detail: { Text("25 minute timer") } icon: {
                Image(systemName: "timer").font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.secondary)
            } trailing: { Image(systemName: "play.fill") }
        case .awake:
            GlanceRow(title: "Keep awake", isOn: model.awake.isAwake, hint: model.awake.isOn ? "Turns it off" : "Turns it on") { model.awake.toggle() } detail: {
                Text(model.awake.summary)
            } icon: {
                Image(systemName: model.awake.isAwake ? "cup.and.saucer.fill" : "cup.and.saucer").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(model.awake.isAwake ? model.accent : Ink.secondary)
            } trailing: {
                Image(systemName: "power").foregroundStyle(model.awake.isOn ? model.accent : Ink.secondary)
            }
        }
    }
}

/// With an action the whole row is the button, not just the symbol at its end.
struct GlanceRow<Detail: View, Icon: View, Trailing: View>: View {
    let title: String
    var isOn = false
    var hint = ""
    var action: (() -> Void)?
    @ViewBuilder var detail: Detail
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing

    var body: some View {
        if let action {
            Button(action: action) { row }.buttonStyle(LiftButton(isOn: isOn)).accessibilityHint(hint)
        } else {
            row.modifier(LiftSurface())
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            icon.frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                detail.font(.system(size: 11)).foregroundStyle(Ink.secondary).monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            trailing.font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.secondary).frame(minWidth: 28)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity)
    }
}

struct TodayView: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 18) {
                Text(context.date.formatted(.dateTime.day()))
                    .font(.system(size: 92, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.62)], startPoint: .top, endPoint: .bottom))
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.date.formatted(.dateTime.weekday(.wide))).font(.system(size: 18, weight: .semibold))
                    Text(context.date.formatted(.dateTime.month(.wide).year())).font(.system(size: 13)).foregroundStyle(Ink.secondary)
                    Text("Nothing playing").font(.system(size: 11)).foregroundStyle(Ink.tertiary).padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
        }
        .frame(maxHeight: .infinity)
    }
}

struct PlayerView: View {
    let model: AppModel
    let song: NowPlaying

    var body: some View {
        HStack(spacing: 16) {
            Button { model.media.openPlayer() } label: {
                Cover(image: model.media.artwork, size: 124, radius: 14)
                    // The cover lights the space around it.
                    .shadow(color: model.media.tint.opacity(song.isPlaying ? 0.34 : 0), radius: 22)
                    .scaleEffect(song.isPlaying ? 1 : 0.95)
                    .animation(.spring(response: 0.4, dampingFraction: 0.75), value: song.isPlaying)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open player")
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(song.artist.isEmpty ? song.album : song.artist).font(.system(size: 12.5)).foregroundStyle(Ink.secondary).lineLimit(1).padding(.top, 2)
                Spacer(minLength: 0)
                if let duration = song.duration { Scrubber(song: song, duration: duration, tint: model.mediaTint) { model.media.seek(to: $0) } }
                HStack(spacing: 14) {
                    control("backward.fill", 15, "Previous") { model.media.send(.previous) }
                    control(song.isPlaying ? "pause.fill" : "play.fill", 22, song.isPlaying ? "Pause" : "Play") { model.media.send(.toggle) }
                    control("forward.fill", 15, "Next") { model.media.send(.next) }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
            }
            .frame(height: 124)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func control(_ symbol: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IconButton(size: 36))
        .accessibilityLabel(label)
    }
}

struct Scrubber: View {
    let song: NowPlaying
    let duration: TimeInterval
    let tint: Color
    let seek: (TimeInterval) -> Void
    @State private var dragged: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: song.isPlaying ? 0.5 : 3600)) { context in
            let position = dragged.map { $0 * duration } ?? song.position(at: context.date)
            VStack(spacing: 4) {
                GeometryReader { box in
                    Meter(value: position / duration, tint: tint)
                        .frame(height: hovering || dragged != nil ? 7 : 5)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { dragged = min(1, max(0, $0.location.x / box.size.width)) }
                            .onEnded { _ in
                                if let dragged { seek(dragged * duration) }
                                dragged = nil
                            })
                }
                .frame(height: 12)
                HStack {
                    Text(Clock.position(position))
                    Spacer()
                    Text("-" + Clock.position(duration - position))
                }
                .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Ink.tertiary)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(Clock.position(song.position(at: Date())))
        .accessibilityAdjustableAction { seek(max(0, min(duration, song.position(at: Date()) + ($0 == .increment ? 10 : -10)))) }
    }
}

// MARK: Tools

struct ToolsTab: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            focus
            awake
            eyes
        }
    }

    private func title(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).labelStyle(TightLabel()).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.secondary)
            .frame(height: 19)
    }

    private var focus: some View {
        Card(isOn: model.timer?.isPaused == false, action: model.timer == nil ? nil : { model.toggleTimer() }) {
            VStack(alignment: .leading, spacing: 0) {
                title("Focus", "timer")
                Spacer(minLength: 6)
                if let timer = model.timer {
                    HStack(spacing: 12) {
                        TimerRing(timer: timer, tint: model.accent).frame(width: 44, height: 44)
                        TimerText(timer: timer).font(.system(size: 24, weight: .semibold, design: .rounded))
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 6) {
                        Button(timer.isPaused ? "Resume" : "Pause") { model.toggleTimer() }.buttonStyle(PillButton(fills: true))
                        Button("+5") { model.extendTimer(minutes: 5) }.buttonStyle(PillButton())
                        Button { model.cancelTimer() } label: { Image(systemName: "xmark") }.buttonStyle(PillButton()).accessibilityLabel("Stop timer")
                    }
                } else {
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach([[5, 15], [25, 45]], id: \.self) { row in
                            GridRow {
                                ForEach(row, id: \.self) { minutes in
                                    Button { model.startTimer(minutes: Double(minutes)) } label: {
                                        Text("\(minutes) min").frame(height: 38).frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(TileButton())
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var awake: some View {
        Card(isOn: model.awake.isAwake, action: { model.awake.toggle() }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    title("Keep awake", "cup.and.saucer.fill")
                    Spacer()
                    Switch(isOn: model.awake.isOn, tint: model.accent, label: "Keep awake") { model.awake.toggle() }
                }
                Spacer(minLength: 0)
                Text(model.awake.summary).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    .foregroundStyle(model.awake.isAwake ? Ink.primary : Ink.tertiary)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach([("30 m", 30.0), ("1 h", 60), ("3 h", 180)], id: \.0) { label, minutes in
                            Button(label) { model.awake.start(minutes: minutes) }.buttonStyle(PillButton(fills: true))
                        }
                    }
                    HStack(spacing: 6) {
                        option("Agents", isOn: model.prefs.awakeForAgents, help: "Stays awake while a coding agent works") { model.prefs.awakeForAgents.toggle() }
                        if model.awake.hasLid {
                            option("Non-stop", isOn: model.prefs.nonStop, help: "Stays on with the lid closed") { model.prefs.nonStop.toggle() }
                        }
                    }
                }
            }
        }
    }

    private func option(_ label: String, isOn: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action).buttonStyle(PillButton(prominent: isOn, fills: true)).help(help).accessibilityValue(isOn ? "On" : "Off")
    }

    private var eyes: some View {
        let toggle = {
            model.prefs.eyeBreaks.toggle()
            model.scheduleEyeBreak()
        }
        return Card(isOn: model.prefs.eyeBreaks, action: toggle) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    title("Eye breaks", "eye.fill")
                    Spacer()
                    Switch(isOn: model.prefs.eyeBreaks, tint: model.accent, label: "Eye breaks", action: toggle)
                }
                Spacer(minLength: 0)
                if let next = model.nextEyeBreak {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("Next \(Clock.until(next, now: context.date))").font(.system(size: 13, weight: .medium)).monospacedDigit()
                    }
                } else {
                    Text("Off").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.tertiary)
                }
                Spacer(minLength: 0)
                Text("Every 20 minutes, look far away for 20 seconds.")
                    .font(.system(size: 11)).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct TileButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration) }

    private struct Look: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                .modifier(LiftSurface(radius: 10, isLifted: hovering, isPressed: configuration.isPressed))
                .onHover { hovering = $0 }
        }
    }
}

/// The system switch dims in panels that aren't the active window, so this one is drawn.
struct Switch: View {
    let isOn: Bool
    let tint: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { SwitchShape(isOn: isOn, tint: tint) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(isOn ? "On" : "Off")
    }
}

struct SwitchShape: View {
    let isOn: Bool
    let tint: Color

    var body: some View {
        Capsule().fill(isOn ? tint : .white.opacity(0.18))
            .frame(width: 32, height: 19)
            .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(isOn ? .black : .white).padding(2.5) }
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isOn)
    }
}
