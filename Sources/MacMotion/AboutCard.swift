import SwiftUI

struct AboutCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 60, height: 60)
                .scaleEffect(hovering && !reduceMotion ? 1.08 : 1)
                .rotationEffect(.degrees(hovering && !reduceMotion ? -6 : 0))
                .animation(.spring(duration: 0.4, bounce: 0.55), value: hovering)
                .onHover { hovering = $0 }
                .accessibilityHidden(true)
            Text("Mac Motion").font(.system(size: 16, weight: .semibold, design: .rounded))
            Text("Version \(version)").font(.system(size: 11)).foregroundStyle(.secondary)
            Text("Built by hajorda").font(.system(size: 13, weight: .medium))
            HStack(spacing: 12) {
                Link("ablt.dev", destination: URL(string: "https://ablt.dev")!)
                Link("Website", destination: URL(string: "https://hajorda.github.io/mac-motion/")!)
                Link("GitHub", destination: URL(string: "https://github.com/Hajorda/mac-motion")!)
            }
            .font(.system(size: 12))
            Text("Knows when your MacBook is still and when it is moving, using its built-in motion sensor. Your data stays on this Mac.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
            Link("Sensor research: olvvier/apple-silicon-accelerometer",
                 destination: URL(string: "https://github.com/olvvier/apple-silicon-accelerometer")!)
                .font(.system(size: 11))
            Divider().padding(.vertical, 4)
            UpdateCheck(version: version)
            Button("Show welcome guide") { model.showWelcome() }
                .buttonStyle(PressStyle())
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}
