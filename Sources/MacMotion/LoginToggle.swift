import ServiceManagement
import SwiftUI

/// "Launch at login", read from and written to the system's login items.
struct LoginToggle: View {
    @Environment(AppModel.self) private var model
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    private var installed: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Launch at login").font(.system(size: 12))
                Spacer()
                Toggle("Launch at login", isOn: Binding(get: { status == .enabled || status == .requiresApproval },
                                                        set: set))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    .disabled(model.demo)
            }
            if status == .requiresApproval {
                Button("Allow it in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link).font(.system(size: 11))
            } else if let failure {
                note(failure)
            } else if !installed {
                note("Best after moving the app to Applications.")
            }
        }
        // The setting can also be changed in System Settings, so read it again when the window returns.
        .onChange(of: model.windowVisible) { status = SMAppService.mainApp.status }
        .onAppear { status = SMAppService.mainApp.status }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 10)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failure = nil
        } catch {
            failure = "macOS refused: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}
