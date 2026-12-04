import AppKit
import MotionCore
import SwiftUI

/// `MacMotion --snapshots <folder>` has the app draw its own screens, at the display's full
/// resolution, for the README and website. It uses made-up data in a temporary database.
/// Run the bare binary (see scripts/make-screenshots.sh) so the app's settings are left alone.
enum Snapshots {
    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--snapshots"), i + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[i + 1], isDirectory: true)
    }

    static let database = FileManager.default.temporaryDirectory
        .appendingPathComponent("macmotion-snapshots-\(ProcessInfo.processInfo.processIdentifier).db").path

    /// A month of believable days and a few labelled recordings.
    static func seed(_ path: String) {
        guard let store = Store(path: path) else { return }
        var random = Generator(state: 7)
        let now = Date().timeIntervalSince1970
        let midnight = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        store.begin()
        for back in (0..<30).reversed() {
            var t = back == 0 ? max(midnight, now - 9 * 3600) : midnight - Double(back) * 86400 + 9 * 3600
            let end = back == 0 ? now - 120 : t + Double.random(in: 5...10, using: &random) * 3600
            var moving = false
            while t < end {
                let length = Double.random(in: moving ? 2...16 : 12...65, using: &random) * 60
                let id = store.addSegment(moving ? .moving : .still, at: t)
                store.extendSegment(id, to: min(end, t + length))
                // Now and then a break in which nothing was measured.
                t += length + (Int.random(in: 0..<6, using: &random) == 0 ? 2400 : 0)
                moving.toggle()
            }
        }
        let activities: [(label: String, strength: Double, rhythm: Double)] =
            [("Typing", 0.006, 6), ("Lap", 0.018, 1.2), ("Carrying", 0.09, 2)]
        for (n, activity) in (activities + activities).enumerated() {
            let start = now - 86400 + Double(n) * 600
            let id = store.startRecording(label: activity.label, at: start)
            for i in 0..<(150 * 50) {
                let s = Double(i) / 50
                let wave = activity.strength * sin(s * activity.rhythm * 2 * .pi)
                func noise() -> Double { Double.random(in: -1...1, using: &random) * activity.strength }
                store.add(Sample(t: start + s, ax: noise(), ay: noise(), az: -0.99 + wave + noise(),
                                 gx: noise() * 120, gy: noise() * 120, gz: noise() * 120, jolt: 0), to: id)
            }
            store.stopRecording(id, at: start + 150)
        }
        store.commit()
    }

    @MainActor
    static func take(into folder: URL, model: AppModel, panel: NSWindow) {
        Task { @MainActor in
            func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            NSApp.appearance = NSAppearance(named: .darkAqua)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let window = NSApp.windows.first(where: { $0.title == "Mac Motion" }) else { exit(1) }
            window.setContentSize(NSSize(width: 680, height: 720))
            window.center()
            // Kept in front: a hidden window stops updating.
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces]
            panel.collectionBehavior = [.canJoinAllSpaces]
            panel.orderOut(nil)
            model.setVisible(.window, true)
            model.show(.now)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)

            // `--preview` captures the welcome guide and About card instead, for checking them.
            if CommandLine.arguments.contains("--preview") {
                model.showWelcome()
                for page in 1...WelcomeView.pages {
                    await pause(3)
                    _ = save(window, to: folder.appendingPathComponent("welcome\(page).png"), radius: 16)
                    if page < WelcomeView.pages { model.turnWelcome(by: 1) }
                }
                window.orderOut(nil)
                let about = NSWindow(contentViewController: NSHostingController(
                    rootView: AboutCard().environment(model).frame(width: 520).padding(20)))
                about.collectionBehavior = [.canJoinAllSpaces]
                about.level = .floating
                about.makeKeyAndOrderFront(nil)
                await pause(2)
                _ = save(about, to: folder.appendingPathComponent("about.png"), radius: 12)
                for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: database + suffix) }
                exit(0)
            }

            // The demo sensor moves for 7 of every 16 seconds. At 71 s the chart holds several
            // bursts and the Mac has just settled, so the picture is calm and the chart is full.
            print("Collecting a minute of demo data…")
            await pause(71)
            var ok = save(window, to: folder.appendingPathComponent("now.png"), radius: 16)
            for tab in [Tab.today, .history, .record] {
                if tab == .record { model.setRecognising(true) }
                model.show(tab)
                await pause(tab == .record ? 6 : 2.5)
                ok = save(window, to: folder.appendingPathComponent("\(tab.rawValue.lowercased()).png"), radius: 16) && ok
            }
            window.orderOut(nil)
            model.setRecognising(false)
            panel.level = .floating
            panel.makeKeyAndOrderFront(nil)
            await pause(2.5)
            ok = save(panel, to: folder.appendingPathComponent("panel.png"), radius: 12) && ok

            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: database + suffix) }
            exit(ok ? 0 : 1)
        }
    }

    @MainActor
    private static func save(_ window: NSWindow, to url: URL, radius: CGFloat) -> Bool {
        // The frame view includes the title bar buttons.
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let corner = radius * CGFloat(image.width) / view.bounds.width
        context.addPath(CGPath(roundedRect: full, cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.clip()
        context.draw(image, in: full)
        guard let rounded = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: rounded).representation(using: .png, properties: [:]),
              (try? data.write(to: url)) != nil else { return false }
        print("\(url.lastPathComponent) \(image.width)×\(image.height)")
        return true
    }

    /// Repeatable randomness, so retaken pictures look alike.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
