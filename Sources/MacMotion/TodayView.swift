import MotionCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var hovered: Segment?

    var body: some View {
        let still = model.total(.still), moving = model.total(.moving)
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                stat("Still", still, share: still / max(1, still + moving), color: Theme.still).appear(0)
                stat("Moving", moving, share: moving / max(1, still + moving), color: Theme.moving).appear(1)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Timeline").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(caption).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                }
                Timeline(hovered: $hovered)
                HStack {
                    Text(model.segments.first.map { formatClock($0.start) } ?? "")
                    Spacer()
                    Text("now")
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .card().appear(2)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Latest periods").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Export CSV") { model.exportDay() }.buttonStyle(PressStyle())
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.segments.reversed().prefix(100)) { segment in
                            row(segment).transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(duration: 0.4), value: model.segments.count)
                }
            }
            .padding(16)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            .appear(3)
        }
    }

    private var caption: String {
        guard let s = hovered else { return "hover to inspect · empty = not measured" }
        return "\(s.state == .moving ? "Moving" : "Still")  \(formatClock(s.start)) – \(formatClock(s.end))  ·  \(formatDuration(s.duration))"
    }

    private func stat(_ title: String, _ seconds: Double, share: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(formatDuration(seconds))
                .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.snappy, value: Int(seconds))
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(color).frame(width: geometry.size.width * share)
                        .animation(.spring(duration: 0.8), value: share)
                }
            }
            .frame(height: 4)
        }
        .card()
    }

    private func row(_ segment: Segment) -> some View {
        HStack {
            Circle().fill(segment.state == .moving ? Theme.moving : Theme.still).frame(width: 7, height: 7)
            Text(segment.state == .moving ? "Moving" : "Still")
            Spacer()
            Text(formatClock(segment.start)).foregroundStyle(.secondary)
            Text(formatDuration(segment.duration)).frame(width: 70, alignment: .trailing)
        }
        .font(.system(size: 12).monospacedDigit())
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider().opacity(0.5) }
    }
}

private struct Timeline: View {
    @Environment(AppModel.self) private var model
    @Binding var hovered: Segment?
    @State private var grown = false

    var body: some View {
        GeometryReader { geometry in
            let start = model.segments.first?.start ?? model.now
            let span = max(60, model.now - start)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.05))
                Canvas { canvas, size in
                    // Still first, then moving, so short movements stay visible.
                    for state in [MotionState.still, .moving] {
                        for s in model.segments where s.state == state {
                            let rect = CGRect(x: (s.start - start) / span * size.width, y: 0,
                                              width: max(state == .moving ? 2 : 1, s.duration / span * size.width),
                                              height: size.height)
                            let color = state == .moving ? Theme.moving : Theme.still.opacity(0.45)
                            canvas.fill(Path(rect), with: .color(hovered?.id == s.id ? .primary : color))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .mask(alignment: .leading) { Rectangle().frame(width: grown ? geometry.size.width : 0) }
            }
            .onContinuousHover { phase in
                guard case .active(let point) = phase else { return hovered = nil }
                let t = start + point.x / geometry.size.width * span
                let slack = 2 / geometry.size.width * span
                hovered = model.segments.last { t >= $0.start - slack && t <= $0.end + slack }
            }
        }
        .frame(height: 38)
        .onAppear { withAnimation(.easeOut(duration: 0.8).delay(0.2)) { grown = true } }
    }
}
