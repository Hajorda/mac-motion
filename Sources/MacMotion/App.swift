import AppKit
import MotionCore
import SwiftUI

@main
enum Entry {
    static func main() {
        // `MacMotion --check` reads the real sensor for a few seconds without opening a window.
        if CommandLine.arguments.contains("--check") { exit(SensorCheck.run()) }
        Migration.run()
        MacMotionApp.main()
    }
}

struct MacMotionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Mac Motion", id: "main") {
            RootView()
                .environment(delegate.model)
                .frame(minWidth: 620, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 680, height: 720)

        MenuBarExtra {
            MenuPanel().environment(delegate.model)
        } label: {
            MenuLabel(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Snapshots.folder == nil
        ? AppModel(demo: CommandLine.arguments.contains("--demo"))
        : AppModel(demo: true, database: Snapshots.database)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if Snapshots.folder != nil { Snapshots.seed(Snapshots.database) }
        model.start()

        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            // Started at login: stay in the menu bar without putting a window in the way.
            DispatchQueue.main.async { NSApp.windows.first { $0.title == "Mac Motion" }?.close() }
        }
        // `--panel` shows the menu bar panel in an ordinary window, for checking its design.
        if CommandLine.arguments.contains("--panel") || Snapshots.folder != nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MenuPanel().environment(model)))
            window.title = "Panel Preview"
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            preview = window
            if let folder = Snapshots.folder {
                DispatchQueue.main.async { Snapshots.take(into: folder, model: self.model, panel: window) }
            }
        }
    }

    private var preview: NSWindow?

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    // Closing the window keeps measuring from the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum SensorCheck {
    private final class Collected: @unchecked Sendable {
        let lock = NSLock()
        var samples: [Sample] = []
    }

    static func run() -> Int32 {
        let sensor = MotionSensor(), collected = Collected()
        guard sensor.start({ s in collected.lock.withLock { collected.samples.append(s) } }) else {
            print("No motion sensor found.")
            return 1
        }
        Thread.sleep(forTimeInterval: 3)
        sensor.stop()
        let samples = collected.lock.withLock { collected.samples }
        guard !samples.isEmpty else { print("Sensor opened but sent nothing."); return 1 }
        let n = Double(samples.count)
        let gravity = samples.reduce(0) { $0 + ($1.ax * $1.ax + $1.ay * $1.ay + $1.az * $1.az).squareRoot() } / n
        let jolts = samples.dropFirst(10).map(\.jolt).sorted()
        print(String(format: "samples %d in 3 s, mean |acceleration| %.3f g", samples.count, gravity))
        if !jolts.isEmpty {
            print(String(format: "jolt: median %.4f g, largest %.4f g", jolts[jolts.count / 2], jolts[jolts.count - 1]))
        }
        return 0
    }
}
