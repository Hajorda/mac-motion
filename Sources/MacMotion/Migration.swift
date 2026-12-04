import Foundation

/// Version 0.3 changed the app identifier. Settings saved under the old one are carried over once.
/// Measurements live in Application Support/MacMotion, which did not change.
enum Migration {
    static let identifier = "dev.ablt.macmotion"
    private static let previous = "local.macmotion"
    private static let done = "migratedFromLocal"

    static func run(_ defaults: UserDefaults = .standard) {
        guard Bundle.main.bundleIdentifier == identifier, !defaults.bool(forKey: done) else { return }
        let current = defaults.persistentDomain(forName: identifier) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: previous) ?? [:] where current[key] == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: done)
    }
}
