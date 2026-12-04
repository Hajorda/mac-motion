import MotionCore
import SwiftUI

/// Shown on first launch: is the sensor working, calibrate, try a knock.
struct WelcomeView: View {
    static let pages = 3

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var bindable = model
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Theme.color(model.state))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: model.lastKnock?.at)
                .frame(height: 72)
                .accessibilityHidden(true)
            Group {
                switch model.welcomePage {
                case 0: sensor
                case 1: calibration
                default: knock(enabled: $bindable.knocksEnabled)
                }
            }
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity))
            .id(model.welcomePage)
            Spacer(minLength: 0)
            dots
            HStack {
                Button("Skip") { model.finishWelcome() }
                    .buttonStyle(PressStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.welcomePage > 0 {
                    Button("Back") { model.turnWelcome(by: -1) }.buttonStyle(PressStyle())
                }
                Button(model.welcomePage == Self.pages - 1 ? "Done" : "Continue") { model.turnWelcome(by: 1) }
                    .buttonStyle(PressStyle(tint: Theme.still, filled: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .multilineTextAlignment(.center)
    }

    private var symbol: String {
        switch model.welcomePage {
        case 0: model.state == .moving ? "waveform.path" : "laptopcomputer"
        case 1: "scope"
        default: "hand.tap"
        }
    }

    private var sensor: some View {
        page("Welcome to Mac Motion",
             "It reads the motion sensor inside your MacBook to tell whether it is still or moving.") {
            if let problem = model.problem {
                status("exclamationmark.triangle.fill", problem, .orange)
            } else if model.paused {
                Button("Resume measuring") { model.setPaused(false) }
                    .buttonStyle(PressStyle(tint: Theme.still, filled: true))
            } else if let state = model.state {
                status("checkmark.circle.fill",
                       "Sensor working. Your Mac is \(state == .moving ? "moving" : "still").", Theme.color(state))
                hint("Lift or tilt it gently and watch this change.")
            } else {
                ProgressView().controlSize(.small)
                hint("Waiting for the sensor…")
            }
        }
    }

    private var calibration: some View {
        page("Calibrate for your desk",
             "Put the Mac on a table, press the button and don’t touch it for 5 seconds.") {
            if let until = model.calibratingUntil {
                TimelineView(.animation) { context in
                    ProgressView(value: min(1, 1 - max(0, until.timeIntervalSince(context.date)) / Engine.calibrationSeconds)) {
                        Text("Keep still…").font(.system(size: 12))
                    }
                    .tint(Theme.still)
                    .frame(maxWidth: 260)
                }
            } else {
                Button(model.calibrated ? "Calibrate again" : "Start calibration") { model.calibrate() }
                    .buttonStyle(PressStyle(tint: Theme.still, filled: !model.calibrated))
                    .disabled(model.state == nil)
                if model.calibrated {
                    status("checkmark.circle.fill", String(format: "Done. Vibration limit %.4f g.", model.thresholds.accel),
                           Theme.still)
                }
            }
        }
    }

    private func knock(enabled: Binding<Bool>) -> some View {
        page("Try a knock",
             "Wait a second, then knock twice beside the trackpad and pause. Nothing is triggered during this guide.") {
            if let knock = model.lastKnock {
                status("checkmark.circle.fill",
                       "\(knock.count == 2 ? "Double" : "Triple") knock recognised.", Theme.still)
            } else {
                hint("Listening…")
            }
            Toggle("Use knock shortcuts", isOn: enabled)
                .toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
            hint("Choose what they do, and how hard to knock, in Settings.")
        }
    }

    private func page(_ title: String, _ text: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 14) {
            Text(title).font(.system(size: 26, weight: .semibold, design: .rounded))
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: 380)
            VStack(spacing: 10) { content() }
                .frame(maxWidth: .infinity, minHeight: 110)
                .card()
                .frame(maxWidth: 440)
        }
    }

    private func status(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text)
        }
        .font(.system(size: 13, weight: .medium))
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.pages, id: \.self) { i in
                Capsule()
                    .fill(i == model.welcomePage ? Theme.still : Color.primary.opacity(0.15))
                    .frame(width: i == model.welcomePage ? 18 : 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(model.welcomePage + 1) of \(Self.pages)")
    }
}
