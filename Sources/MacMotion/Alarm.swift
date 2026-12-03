import AppKit
import UserNotifications

/// Sound and notification for guard mode. Uses the system volume as it is.
@MainActor
final class Alarm: NSObject, UNUserNotificationCenterDelegate {
    private static let maximumRings = 75     // about one minute
    private var timer: Timer?
    private var rings = 0

    // Notifications need a real app bundle.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    /// Asks for permission to notify while the person is still at the Mac.
    func prepare() {
        center?.delegate = self
        center?.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func start() {
        stop()
        rings = 0
        ring()
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.ring() }
        }
        let content = UNMutableNotificationContent()
        content.title = "Your Mac was moved"
        content.body = "Guard mode noticed movement at \(Date().formatted(date: .omitted, time: .standard))."
        center?.add(UNNotificationRequest(identifier: "guard", content: content, trigger: nil))
        NSApp.requestUserAttention(.criticalRequest)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func ring() {
        guard rings < Self.maximumRings else { return stop() }
        rings += 1
        let sound = NSSound(named: "Sosumi")
        sound?.stop()
        sound?.play()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner] }
}
