import SwiftUI

struct KnockCard: View {
    @Environment(AppModel.self) private var model
    @State private var shortcuts: [String] = []

    var body: some View {
        @Bindable var bindable = model
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Knock shortcuts").font(.system(size: 12, weight: .medium))
                Spacer()
                Toggle("Knock shortcuts", isOn: $bindable.knocksEnabled)
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            Text("Knock two or three times beside the trackpad, then pause.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if model.knocksEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    action("Double knock", $bindable.doubleKnock)
                    action("Triple knock", $bindable.tripleKnock)
                    HStack {
                        Text("Knock strength needed").font(.system(size: 12))
                        Slider(value: Binding(get: { model.knockThreshold }, set: model.setKnockThreshold),
                               in: 0.01...0.15)
                            .accessibilityLabel("Knock strength needed")
                        Text(String(format: "%.3f g", model.knockThreshold))
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    }
                    feedback
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .task { shortcuts = await SystemActions.shortcutNames() }
            }
        }
        .card()
        .animation(.spring(duration: 0.4, bounce: 0.2), value: model.knocksEnabled)
    }

    private var feedback: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.tap")
                .symbolEffect(.bounce, value: model.lastKnock?.at)
            if let knock = model.lastKnock {
                Text("\(knock.count == 2 ? "Double" : "Triple") knock at \(knock.at.formatted(date: .omitted, time: .standard)) · \(knock.outcome)")
                    .contentTransition(.numericText())
            } else {
                Text("Try it now: knocks that are recognised show up here.")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private func action(_ title: String, _ value: Binding<KnockAction>) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            Picker(title, selection: value.kind) {
                ForEach(KnockAction.Kind.allCases, id: \.self) {
                    Text(KnockAction(kind: $0).title).tag($0)
                }
            }
            .labelsHidden().fixedSize()
            if value.wrappedValue.kind == .shortcut {
                Picker("Shortcut for \(title)", selection: value.shortcut) {
                    Text("Choose…").tag("")
                    ForEach(Array(Set(shortcuts + [value.wrappedValue.shortcut])).filter { !$0.isEmpty }.sorted(),
                            id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().frame(maxWidth: 150)
            }
        }
    }
}
