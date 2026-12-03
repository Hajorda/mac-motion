import MotionCore
import SwiftUI

struct RecordView: View {
    @Environment(AppModel.self) private var model
    @State private var label = ""
    @State private var doomed: Recording?

    var body: some View {
        ScrollView {
        VStack(spacing: 18) {
            RecordButton(active: model.recording != nil) { model.toggleRecording(label: label) }
                .padding(.top, 16)
                .appear(0)
            Group {
                if let recording = model.recording {
                    Text("\(recording.label)  ·  \(formatDuration(model.now - recording.start))")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: Int(model.now))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    TextField("What are you doing? e.g. typing on desk", text: $label)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(.primary.opacity(0.05), in: Capsule())
                        .frame(maxWidth: 320)
                        .onSubmit { model.toggleRecording(label: label) }
                        .transition(.opacity.animation(.easeOut(duration: 0.1)))
                }
            }
            .font(.system(size: 13))
            .frame(height: 36)
            .appear(1)

            if model.recording == nil {
                HStack(spacing: 6) {
                    ForEach(["Typing on desk", "On lap", "Carrying", "Resting on desk"], id: \.self) { preset in
                        Button(preset) { label = preset }.buttonStyle(PressStyle())
                    }
                }
                .transition(.opacity)
            }
            ActivityCard().appear(2)

            if model.recordings.isEmpty {
                Text("No recordings yet").font(.callout).foregroundStyle(.secondary)
                    .padding(.top, 40).appear(2)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(model.recordings) { item in
                        row(item).transition(.scale(scale: 0.95).combined(with: .opacity))
                    }
                }
                .appear(3)
            }
        }
        .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
        .onAppear { model.refreshStorage() }
        .confirmationDialog("Delete “\(doomed?.label ?? "")”?",
                            isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } })) {
            Button("Delete", role: .destructive) {
                if let doomed { model.delete(doomed) }
                doomed = nil
            }
        } message: {
            Text("The recorded samples are removed permanently.")
        }
    }

    private func row(_ item: Recording) -> some View {
        let active = model.recording?.id == item.id
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.label).font(.system(size: 13, weight: .medium))
                Text("\(Date(timeIntervalSince1970: item.start).formatted(date: .abbreviated, time: .shortened))  ·  \(formatDuration((item.end ?? model.now) - item.start))  ·  \(item.samples) samples")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
            if active {
                PulsingDot()
            } else {
                Button("CSV") { model.export(item) }.buttonStyle(PressStyle())
                Button { doomed = item } label: { Image(systemName: "trash") }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Delete \(item.label)")
            }
        }
        .card()
    }
}

/// A circle that morphs into a stop square, with a soft pulse while recording.
private struct RecordButton: View {
    let active: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if active {
                    Circle().fill(.red.opacity(0.25))
                        .phaseAnimator([false, true]) { circle, grown in
                            circle.scaleEffect(grown ? 1.45 : 1).opacity(grown ? 0 : 1)
                        } animation: { grown in grown ? .easeOut(duration: 1.4) : .linear(duration: 0.01) }
                }
                Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 2)
                RoundedRectangle(cornerRadius: active ? 7 : 30)
                    .fill(.red)
                    .frame(width: active ? 28 : 58, height: active ? 28 : 58)
            }
            .frame(width: 74, height: 74)
            .scaleEffect(hovering ? 1.06 : 1)
            .animation(.spring(duration: 0.35, bounce: 0.45), value: active)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: hovering)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(active ? "Stop recording" : "Start recording")
    }
}
