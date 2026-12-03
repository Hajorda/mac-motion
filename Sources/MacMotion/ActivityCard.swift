import MotionCore
import SwiftUI

/// Turns activity recognition on, and says what it still needs.
struct ActivityCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Activity recognition").font(.system(size: 12, weight: .medium))
                if model.training { ProgressView().controlSize(.small) }
                Spacer()
                Toggle("Activity recognition",
                       isOn: Binding(get: { model.recognising }, set: model.setRecognising))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            Text("Record at least two activities, a few minutes each. Record each one twice to measure accuracy.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if model.recognising, let report = model.report {
                ForEach(report.collected, id: \.label) { item in
                    progress(item.label, item.seconds)
                }
                Text(summary(report)).font(.system(size: 11, weight: .medium))
            }
        }
        .card()
        .animation(.spring(duration: 0.4), value: model.recognising)
    }

    private func progress(_ label: String, _ seconds: Int) -> some View {
        let ready = seconds >= Activity.windowsNeeded
        // Three minutes fills the bar; thirty seconds is the minimum.
        return HStack(spacing: 8) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(ready ? Theme.still : .secondary)
                .contentTransition(.symbolEffect(.replace))
            Text(label).lineLimit(1).frame(width: 140, alignment: .leading)
            ProgressView(value: min(1, Double(seconds) / 180)).tint(Theme.still)
            Text(formatDuration(Double(seconds))).foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
        }
        .font(.system(size: 11).monospacedDigit())
    }

    private func summary(_ report: ActivityClassifier.Report) -> String {
        guard report.classifier != nil else { return "Needs two activities with at least 30 seconds each." }
        guard let accuracy = report.accuracy else {
            return "Recognising. Accuracy unknown until each activity has two recordings."
        }
        return "Recognising. About \(Int((accuracy * 100).rounded()))% right on recordings it did not learn from."
    }
}
