import CoreAudio
import Foundation

struct KnockAction: Equatable {
    enum Kind: String, CaseIterable {
        case nothing, record, mute, displayOff, shortcut
    }

    var kind = Kind.nothing
    var shortcut = ""

    var title: String {
        switch kind {
        case .nothing: "Nothing"
        case .record: "Start or stop recording"
        case .mute: "Mute or unmute sound"
        case .displayOff: "Turn display off"
        case .shortcut: shortcut.isEmpty ? "Run a Shortcut" : "Run “\(shortcut)”"
        }
    }

    static func load(_ key: String) -> KnockAction {
        let defaults = UserDefaults.standard
        return KnockAction(kind: Kind(rawValue: defaults.string(forKey: key) ?? "") ?? .nothing,
                           shortcut: defaults.string(forKey: key + "Shortcut") ?? "")
    }

    func save(_ key: String) {
        UserDefaults.standard.set(kind.rawValue, forKey: key)
        UserDefaults.standard.set(shortcut, forKey: key + "Shortcut")
    }
}

/// The few things a knock can do. None of them needs extra permissions.
enum SystemActions {
    /// Toggles mute on the default output. Returns false if that device has no mute switch.
    static func toggleMute() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr else { return false }
        address.mSelector = kAudioDevicePropertyMute
        address.mScope = kAudioDevicePropertyScopeOutput
        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr else { return false }
        muted = muted == 0 ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &muted) == noErr
    }

    static func sleepDisplay() {
        launch("/usr/bin/pmset", ["displaysleepnow"])
    }

    static func run(shortcut: String) {
        guard !shortcut.isEmpty else { return }
        launch("/usr/bin/shortcuts", ["run", shortcut])
    }

    static func shortcutNames() async -> [String] {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            guard (try? process.run()) != nil else { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
        }.value
    }

    // Arguments are passed as a list, so a Shortcut's name is never read by a shell.
    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }
}
