import MotionCore
import SwiftUI

struct NowView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 14) {
            Orb()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .appear(0)
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                HStack(spacing: 12) {
                    Text(model.state == nil ? (model.paused ? "the sensor is off" : "waiting for the sensor")
                         : "for \(formatDuration(model.now - model.since))")
                    if model.state != nil { Text("tilt \(Int(model.tilt.rounded()))°") }
                }
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .animation(.snappy, value: Int(model.now - model.since))
                if let activity = model.activityText {
                    Text(activity)
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Theme.color(model.state).opacity(0.14), in: Capsule())
                        .contentTransition(.numericText())
                        .padding(.top, 4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.4), value: model.activityText)
            .appear(1)
            Wave(title: "Vibration", unit: "g", digits: 4, value: \.accel, limit: model.thresholds.accel)
                .appear(2)
            Wave(title: "Rotation", unit: "°/s", digits: 2, value: \.gyro, limit: model.thresholds.gyro)
                .appear(3)
        }
    }

    private var title: String {
        switch model.state {
        case .still: "Still"
        case .moving: "Moving"
        case nil: model.paused ? "Paused" : "No data"
        }
    }
}

/// A soft shape that breathes when the Mac is still and ripples when it moves.
/// The small dot works like a spirit level and slides with the tilt.
private struct Orb: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activity
    @State private var motion = Smoother()

    /// Eases the intensity between frames so the shape never jumps.
    private final class Smoother {
        var level = 0.0
        var phase = 0.0
        var last = 0.0

        func step(to target: Double, at time: Double) {
            let dt = min(0.1, max(0, time - last))
            last = time
            level += (target - level) * min(1, dt * 5)
            phase += dt * (0.7 + level * 5)
        }
    }

    var body: some View {
        let color = Theme.color(model.state)
        ZStack {
            TimelineView(.animation(minimumInterval: activity == .inactive ? 1 / 12 : 1 / 30,
                                    paused: reduceMotion || !model.windowVisible)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                Canvas { canvas, size in
                    motion.step(to: model.intensity, at: time)
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let base = min(size.width, size.height) * 0.30
                    let breath = reduceMotion ? 0 : sin(time * 1.4) * 0.025 * (1 - motion.level)

                    // Ripples travel outwards while moving.
                    for ring in 0..<3 {
                        let progress = (motion.phase * 0.18 + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
                        let radius = base * (1.05 + progress * 0.6)
                        canvas.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                             width: radius * 2, height: radius * 2)),
                                      with: .color(color.opacity((1 - progress) * 0.35 * motion.level)),
                                      lineWidth: 1)
                    }
                    for layer in 0..<3 {
                        let shift = Double(layer) * 2.1
                        let path = blob(center: center, radius: base * (1 + breath - Double(layer) * 0.09),
                                        wobble: 0.008 + motion.level * 0.12, phase: motion.phase + shift)
                        canvas.fill(path, with: .color(color.opacity(0.10 + Double(layer) * 0.07)))
                        if layer == 0 { canvas.stroke(path, with: .color(color.opacity(0.55)), lineWidth: 1.2) }
                    }
                }
                .drawingGroup()
            }
            Circle()
                .strokeBorder(.primary.opacity(0.15))
                .frame(width: 26, height: 26)
            Circle()
                .fill(color)
                .frame(width: 14, height: 14)
                .shadow(color: color.opacity(0.7), radius: 8)
                .offset(x: model.lean.width * 46, y: model.lean.height * 46)
                .animation(.spring(duration: 0.6, bounce: 0.35), value: model.lean)
        }
        .animation(.easeInOut(duration: 0.6), value: model.state)
        .accessibilityElement()
        .accessibilityLabel("Motion indicator, tilt \(Int(model.tilt)) degrees")
    }

    private func blob(center: CGPoint, radius: Double, wobble: Double, phase: Double) -> Path {
        var path = Path()
        let steps = 120
        for i in 0...steps {
            let angle = Double(i) / Double(steps) * 2 * .pi
            let ripple = sin(angle * 3 + phase * 1.7) * 0.5 + sin(angle * 5 - phase * 2.3) * 0.3
                + sin(angle * 2 + phase) * 0.2
            let r = radius * (1 + ripple * wobble)
            let point = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// Scrolling line chart of the last 60 seconds, with the "moving" threshold.
private struct Wave: View {
    @Environment(AppModel.self) private var model
    let title: String
    let unit: String
    let digits: Int
    let value: KeyPath<Point, Double>
    let limit: Double
    @State private var cursor: CGFloat?
    /// Last drawn width, used to map the pointer to a time.
    @State private var width = Width()
    private final class Width { var value: CGFloat = 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(readout).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
            }
            TimelineView(.animation(minimumInterval: 1 / 12, paused: !model.windowVisible)) { context in
                Canvas { canvas, size in
                    draw(canvas, size, now: context.date.timeIntervalSince1970 - Detector.hop)
                }
                .drawingGroup()
            }
            .frame(height: 54)
            .clipped()
            .onContinuousHover { phase in
                if case .active(let location) = phase { cursor = location.x } else { cursor = nil }
            }
            .overlay {
                GeometryReader { geometry in
                    if let cursor {
                        Rectangle().fill(.primary.opacity(0.25)).frame(width: 1, height: geometry.size.height)
                            .offset(x: cursor)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .card()
    }

    private var readout: String {
        let point: Point?
        var prefix = ""
        if let cursor, width.value > 0 {
            let t = model.now - (1 - cursor / width.value) * AppModel.historySeconds
            point = model.history.min { abs($0.id - t) < abs($1.id - t) }
            if let point { prefix = formatClock(point.id) + "  ·  " }
        } else {
            point = model.history.last
        }
        guard let point else { return "–" }
        return prefix + String(format: "%.\(digits)f %@  (limit %.\(digits)f)", point[keyPath: value], unit, limit)
    }

    private func draw(_ canvas: GraphicsContext, _ size: CGSize, now: Double) {
        width.value = size.width
        let top = max(limit * 2.5, model.history.map { $0[keyPath: value] }.max() ?? 0)
        let y = { (v: Double) in size.height - 2 - v / top * (size.height - 6) }
        var threshold = Path()
        threshold.move(to: CGPoint(x: 0, y: y(limit)))
        threshold.addLine(to: CGPoint(x: size.width, y: y(limit)))
        canvas.stroke(threshold, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        let points = model.history.map {
            CGPoint(x: size.width * (1 - (now - $0.id) / AppModel.historySeconds), y: y($0[keyPath: value]))
        }
        guard let first = points.first, let last = points.last else { return }
        var line = Path()
        line.move(to: first)
        for (a, b) in zip(points, points.dropFirst()) {
            let mid = (a.x + b.x) / 2
            line.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
        }
        var area = line
        area.addLine(to: CGPoint(x: last.x, y: size.height))
        area.addLine(to: CGPoint(x: first.x, y: size.height))
        area.closeSubpath()
        canvas.fill(area, with: .linearGradient(Gradient(colors: [Theme.moving.opacity(0.25), .clear]),
                                                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        canvas.stroke(line, with: .color(Theme.moving), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }
}
