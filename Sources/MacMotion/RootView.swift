import SwiftUI

enum Tab: String, CaseIterable {
    case now = "Now", today = "Today", history = "History", record = "Record", settings = "Settings"
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var pill

    private var tab: Tab { model.tab }

    var body: some View {
        Group {
            if model.welcoming {
                WelcomeView().transition(.opacity)
            } else {
                main.transition(.opacity)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .background {
            ZStack {
                Rectangle().fill(.background)
                RadialGradient(colors: [Theme.color(model.state).opacity(0.13), .clear],
                               center: .top, startRadius: 0, endRadius: 520)
                    .animation(.easeInOut(duration: 0.9), value: model.state)
            }
            .ignoresSafeArea()
        }
        .background(VisibilityReader { model.setVisible(.window, $0) })
    }

    private var main: some View {
        VStack(spacing: 20) {
            tabs
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.callout).card()
            }
            if model.guardPhase != .off {
                GuardBanner().transition(.move(edge: .top).combined(with: .opacity))
            }
            if model.paused {
                HStack {
                    Label("Measuring is paused", systemImage: "pause.circle")
                    Spacer()
                    Button("Resume") { model.setPaused(false) }.buttonStyle(PressStyle(tint: Theme.still, filled: true))
                }
                .font(.system(size: 12))
                .card()
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Group {
                switch tab {
                case .now: NowView()
                case .today: TodayView()
                case .history: HistoryView()
                case .record: RecordView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)),
                                    removal: .opacity.animation(.easeOut(duration: 0.1))))
            .id(tab)
        }
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button {
                    model.show(item)
                } label: {
                    HStack(spacing: 5) {
                        Text(item.rawValue)
                        if item == .record && model.recording != nil { PulsingDot() }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tab == item ? .primary : .secondary)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background {
                        if tab == item {
                            Capsule().fill(.primary.opacity(0.1)).matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(Tab.allCases.firstIndex(of: item)! + 1)")))
            }
        }
        .padding(3)
        .background(.primary.opacity(0.04), in: Capsule())
        .overlay(alignment: .trailing) {
            if model.demo {
                Text("DEMO DATA").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange)
                    .fixedSize().offset(x: 84)
            }
        }
    }
}

struct PulsingDot: View {
    @State private var dim = false

    var body: some View {
        Circle().fill(.red).frame(width: 7, height: 7)
            .opacity(dim ? 0.3 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { dim = true } }
    }
}
