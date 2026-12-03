import MotionCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var bindable = model
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("General").font(.system(size: 12, weight: .medium))
                    LoginToggle()
                    Divider()
                    HStack {
                        Text("Show time in menu bar").font(.system(size: 12))
                        Spacer()
                        Toggle("Show time in menu bar", isOn: $bindable.showsMenuTime)
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    }
                }
                .card().appear(0)

            slider("Vibration limit", value: model.thresholds.accel, range: 0.002...0.06, format: "%.4f g") {
                model.setThresholds(Thresholds(accel: $0, gyro: model.thresholds.gyro))
            }
            .appear(0)
            slider("Rotation limit", value: model.thresholds.gyro, range: 0.2...8, format: "%.2f °/s") {
                model.setThresholds(Thresholds(accel: model.thresholds.accel, gyro: $0))
            }
            .appear(1)

            VStack(alignment: .leading, spacing: 12) {
                Text("Calibrate").font(.system(size: 12, weight: .medium))
                Text("Put your Mac on a table, press the button and don’t touch it for 5 seconds.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                if let until = model.calibratingUntil {
                    TimelineView(.animation) { context in
                        let left = max(0, until.timeIntervalSince(context.date))
                        ProgressView(value: 1 - left / Engine.calibrationSeconds) {
                            Text("Keep still…").font(.system(size: 12))
                        }
                        .tint(Theme.still)
                    }
                    .transition(.opacity)
                } else {
                    HStack {
                        Button("Start calibration") { model.calibrate() }
                            .buttonStyle(PressStyle(tint: Theme.still, filled: true))
                        Button("Reset to defaults") { model.setThresholds(Thresholds()) }
                            .buttonStyle(PressStyle())
                    }
                    .transition(.opacity)
                }
            }
            .card()
            .animation(.easeInOut(duration: 0.25), value: model.calibratingUntil)
            .appear(2)

            Text("Lower limits react to smaller movements.")
                .font(.system(size: 11)).foregroundStyle(.secondary)

            KnockCard().appear(3)
            DataCard().appear(4)
            AboutCard().appear(5)
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, format: String,
                        set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(String(format: format, value)).font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary).contentTransition(.numericText())
            }
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set), in: range)
                .accessibilityLabel(title)
        }
        .card()
    }
}
