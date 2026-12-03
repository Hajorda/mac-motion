import Charts
import MotionCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var range = 7
    @State private var days: [DaySummary] = []
    @State private var picked: Date?
    @State private var cell: (day: Int, hour: Int)?
    @State private var grown = false

    private let refresh = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Range", selection: $range) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                .appear(0)
                chart.appear(1)
                heatmap.appear(2)
                table.appear(3)
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
        .onAppear { load() }
        .onChange(of: range) { load() }
        .onReceive(refresh) { _ in if model.windowVisible { load() } }
    }

    private func load() {
        days = model.history(days: range)
        grown = false
        withAnimation(.spring(duration: 0.7, bounce: 0.2)) { grown = true }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Hours per day").font(.system(size: 12, weight: .medium))
                Spacer()
                Text(caption).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(days) { day in
                    ForEach([("Still", day.still, MotionState.still), ("Moving", day.moving, .moving)], id: \.0) { item in
                        BarMark(x: .value("Day", day.day, unit: .day),
                                y: .value("Hours", grown ? item.1 / 3600 : 0))
                            .foregroundStyle(by: .value("State", item.0))
                            .cornerRadius(3)
                            .opacity(picked == nil || isPicked(day) ? 1 : 0.4)
                    }
                }
            }
            .chartForegroundStyleScale(["Still": Theme.still.opacity(0.65), "Moving": Theme.moving])
            .chartXSelection(value: $picked)
            .frame(height: 170)
        }
        .card()
    }

    private func isPicked(_ day: DaySummary) -> Bool {
        picked.map { Calendar.current.isDate($0, inSameDayAs: day.day) } ?? false
    }

    private var caption: String {
        if let day = days.first(where: isPicked) {
            return "\(name(day.day))  ·  still \(formatDuration(day.still))  ·  moving \(formatDuration(day.moving))"
        }
        return days.allSatisfy { $0.measured == 0 } ? "nothing measured yet" : "hover a day"
    }

    private var heatmap: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("When it moves").font(.system(size: 12, weight: .medium))
                Spacer()
                Text(cellCaption).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                let height = geometry.size.height / Double(max(1, days.count))
                let width = geometry.size.width / 24
                Canvas { canvas, _ in
                    for (row, day) in days.enumerated() {
                        for hour in 0..<24 {
                            let rect = CGRect(x: Double(hour) * width, y: Double(row) * height,
                                              width: width - 2, height: max(1, height - 2))
                            let measured = day.measuredByHour[hour]
                            // Square root so that a few minutes of movement are still visible.
                            let share = measured > 0 ? (day.movingByHour[hour] / measured).squareRoot() : 0
                            let color: Color = measured == 0 ? .primary.opacity(0.04)
                                : share == 0 ? Theme.still.opacity(0.25) : Theme.moving.opacity(0.25 + share * 0.75)
                            canvas.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                        }
                    }
                    if let cell {
                        canvas.stroke(Path(roundedRect: CGRect(x: Double(cell.hour) * width, y: Double(cell.day) * height,
                                                               width: width - 2, height: max(1, height - 2)),
                                           cornerRadius: 2), with: .color(.primary), lineWidth: 1)
                    }
                }
                .onContinuousHover { phase in
                    guard case .active(let p) = phase, !days.isEmpty else { return cell = nil }
                    cell = (min(days.count - 1, max(0, Int(p.y / height))), min(23, max(0, Int(p.x / width))))
                }
            }
            .frame(height: range == 7 ? 112 : 240)
            HStack {
                ForEach(["00", "06", "12", "18", "24"], id: \.self) {
                    Text($0)
                    if $0 != "24" { Spacer() }
                }
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
            Text("Rows are days, newest at the bottom. Green: still. Blue: moving, stronger when more. Blank: not measured.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .card()
    }

    private var cellCaption: String {
        guard let cell, cell.day < days.count else { return "hover a square" }
        let day = days[cell.day]
        let measured = day.measuredByHour[cell.hour]
        let time = "\(name(day.day)) \(String(format: "%02d:00", cell.hour))"
        return measured == 0 ? "\(time)  ·  not measured"
            : "\(time)  ·  moving \(formatDuration(day.movingByHour[cell.hour])) of \(formatDuration(measured))"
    }

    private var table: some View {
        DisclosureGroup("Days as a table") {
            VStack(spacing: 4) {
                ForEach(days.reversed().filter { $0.measured > 0 }) { day in
                    HStack {
                        Text(name(day.day))
                        Spacer()
                        Text("still \(formatDuration(day.still))").frame(width: 130, alignment: .trailing)
                        Text("moving \(formatDuration(day.moving))").frame(width: 140, alignment: .trailing)
                    }
                    .font(.system(size: 11).monospacedDigit())
                }
            }
            .padding(.top, 6)
        }
        .font(.system(size: 12))
        .card()
    }

    private func name(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
