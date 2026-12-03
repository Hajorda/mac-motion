import MotionCore
import SwiftUI

struct MenuPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            header.appear(0)
            Sparkline().appear(1)
            today.appear(2)
            HStack(spacing: 8) {
                Button {
                    model.toggleRecording(label: "")
                } label: {
                    tile(model.recording == nil ? "record.circle" : "stop.fill",
                         model.recording.map { formatDuration(model.now - $0.start) } ?? "Record")
                }
                .buttonStyle(PressStyle(tint: .red, filled: model.recording != nil))
                Button {
                    model.setPaused(!model.paused)
                } label: {
                    tile(model.paused ? "play.fill" : "pause.fill", model.paused ? "Resume" : "Pause")
                }
                .buttonStyle(PressStyle(tint: model.paused ? Theme.still : .primary, filled: model.paused))
            }
            .appear(3)
            GuardBanner().appear(4)

            Divider()
            HStack {
                Button("Open app") { open(nil) }
                    .buttonStyle(PressStyle())
                Button { open(.settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(PressStyle())
                    .keyboardShortcut(",")
                    .help("Settings")
                    .accessibilityLabel("Settings")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(PressStyle())
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 290)
        .background(VisibilityReader { model.setVisible(.panel, $0) })
    }

    private var header: some View {
        HStack(spacing: 12) {
            BreathingDot(color: model.guardPhase == .triggered ? .red : Theme.color(model.state))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text(subtitle)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: Int(model.now))
            }
            Spacer()
            if model.demo { Text("DEMO").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange) }
        }
        .animation(.spring(duration: 0.4), value: model.state)
    }

    private var title: String {
        if model.paused { return "Paused" }
        switch model.state {
        case .still: return "Still"
        case .moving: return "Moving"
        case nil: return "No data"
        }
    }

    private var subtitle: String {
        if let problem = model.problem { return problem }
        if model.paused { return "the sensor is off" }
        guard model.state != nil else { return "waiting for the sensor" }
        return model.activityText
            ?? "for \(formatDuration(model.now - model.since))  ·  tilt \(Int(model.tilt.rounded()))°"
    }

    private var today: some View {
        let still = model.total(.still), moving = model.total(.moving)
        let share = moving / max(1, still + moving)
        return VStack(spacing: 6) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(still + moving > 0 ? Theme.still.opacity(0.6) : .primary.opacity(0.08))
                    Capsule().fill(Theme.moving).frame(width: geometry.size.width * share)
                }
                .animation(.spring(duration: 0.7), value: share)
            }
            .frame(height: 5)
            HStack {
                Text("Still today \(formatDuration(still))")
                Spacer()
                Text("Moving \(formatDuration(moving))")
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func tile(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).contentTransition(.symbolEffect(.replace))
            Text(text).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private func open(_ tab: Tab?) {
        if let tab { model.show(tab) }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// The guard control, used in the panel and as a banner in the main window.
struct GuardBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: model.guardPhase == .triggered)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium))
                if case .arming(let until) = model.guardPhase {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        let left = Int(max(0, until - context.date.timeIntervalSince1970).rounded(.up))
                        caption(left > 0 ? "put it down · \(left)s" : "waiting until it is still")
                            .contentTransition(.numericText())
                    }
                } else {
                    caption(detail)
                }
            }
            Spacer()
            if model.guardPhase == .off {
                Button("Arm") { model.arm() }.buttonStyle(PressStyle())
            } else {
                Button("Disarm") { model.disarm() }
                    .buttonStyle(PressStyle(tint: tint, filled: model.guardPhase == .triggered))
            }
        }
        .padding(10)
        .background(tint.opacity(model.guardPhase == .triggered ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
    }

    private var icon: String {
        switch model.guardPhase {
        case .off, .arming: "shield"
        case .armed: "shield.fill"
        case .triggered: "exclamationmark.shield.fill"
        }
    }

    private var tint: Color {
        switch model.guardPhase {
        case .off: .primary
        case .arming, .armed: Theme.still
        case .triggered: .red
        }
    }

    private var title: String {
        switch model.guardPhase {
        case .off: "Guard"
        case .arming: "Arming"
        case .armed: "Guard armed"
        case .triggered: "Mac moved!"
        }
    }

    private var detail: String {
        switch model.guardPhase {
        case .off: "alarm if the Mac is moved"
        case .armed: "keep lid open, sound on"
        case .triggered: "disarm to stop"
        case .arming: ""
        }
    }
}

private struct BreathingDot: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion || !model.panelVisible)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let speed = model.state == .moving || model.guardPhase == .triggered ? 7.0 : 1.6
            let pulse = reduceMotion || model.paused ? 0 : (sin(time * speed) + 1) / 2
            ZStack {
                Circle().fill(color.opacity(0.18)).scaleEffect(0.75 + pulse * 0.25)
                Circle().fill(color).frame(width: 14, height: 14).shadow(color: color.opacity(0.6), radius: 3 + pulse * 4)
            }
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }
}

private struct Sparkline: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { canvas, size in
                let points = model.history
                let limit = model.thresholds.accel
                let top = max(limit * 2.5, points.map(\.accel).max() ?? 0)
                let y = { (v: Double) in size.height - 2 - v / top * (size.height - 4) }
                var threshold = Path()
                threshold.move(to: CGPoint(x: 0, y: y(limit)))
                threshold.addLine(to: CGPoint(x: size.width, y: y(limit)))
                canvas.stroke(threshold, with: .color(.secondary.opacity(0.4)),
                              style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                var line = Path()
                for (i, p) in points.enumerated() {
                    let point = CGPoint(x: size.width * (1 - (model.now - p.id) / AppModel.historySeconds), y: y(p.accel))
                    if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
                }
                canvas.stroke(line, with: .color(Theme.moving),
                              style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 34)
            .clipped()
            Text("vibration, last 60 s").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Vibration over the last 60 seconds")
    }
}
