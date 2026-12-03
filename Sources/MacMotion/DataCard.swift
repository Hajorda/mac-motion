import SwiftUI

/// Storage use, automatic cleanup and deletion. Everything destructive asks first.
struct DataCard: View {
    @Environment(AppModel.self) private var model
    @State private var request: Request?

    private enum Request: Equatable {
        case retention(days: Int, removed: Int)
        case history, recordings
    }

    private static let choices = [(0, "Forever"), (365, "1 year"), (90, "90 days"), (30, "30 days")]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Data").font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(model.diskUsage.formatted(.byteCount(style: .file))) on this Mac")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Picker("Keep still/moving history", selection: Binding(get: { model.retentionDays }, set: choose)) {
                ForEach(Self.choices, id: \.0) { Text($0.1).tag($0.0) }
            }
            .font(.system(size: 12))
            Text("Recordings are kept until you delete them.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            HStack {
                Button("Delete history…") { request = .history }.buttonStyle(PressStyle(tint: .red))
                Button("Delete all recordings…") { request = .recordings }
                    .buttonStyle(PressStyle(tint: .red))
                    .disabled(model.recordings.isEmpty)
            }
        }
        .card()
        .onAppear { model.refreshStorage() }
        .confirmationDialog(title, isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } })) {
            Button("Delete", role: .destructive, action: confirm)
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func choose(_ days: Int) {
        let removed = model.periodsRemoved(byKeeping: days)
        if removed > 0 {
            request = .retention(days: days, removed: removed)
        } else {
            model.setRetention(days: days)
        }
    }

    private var title: String {
        switch request {
        case .retention(let days, let removed): "Keep \(days) days and delete \(removed) older periods?"
        case .history: "Delete all still/moving history?"
        case .recordings: "Delete all recordings?"
        case nil: ""
        }
    }

    private func confirm() {
        switch request {
        case .retention(let days, _): model.setRetention(days: days)
        case .history: model.deleteHistory()
        case .recordings: model.deleteAllRecordings()
        case nil: break
        }
        request = nil
    }
}
