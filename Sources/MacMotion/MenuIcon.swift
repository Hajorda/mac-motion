import AppKit
import MotionCore
import SwiftUI

struct MenuLabel: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 3) {
            Image(nsImage: icon)
            if !model.menuText.isEmpty { Text(model.menuText).monospacedDigit() }
        }
    }

    /// Monochrome like other menu bar icons; red only for recording and the alarm.
    private var icon: NSImage {
        switch model.guardPhase {
        case .triggered: return symbol("exclamationmark.shield.fill", "Alarm: Mac was moved", tint: .systemRed)
        case .armed: return symbol("shield.fill", "Guard armed")
        case .arming: return symbol("shield", "Guard arming")
        case .off: break
        }
        if model.paused { return symbol("pause.circle", "Paused") }
        if model.recording != nil { return symbol("record.circle.fill", "Recording", tint: .systemRed) }
        if let frame = model.iconFrame {
            // A short sweep of the bars marks the change of state.
            let level = [0.2, 0.5, 0.8, 1.0, 0.7, 0.4][frame % 6]
            return symbol("waveform", "Changing", value: level)
        }
        switch model.state {
        case .moving: return symbol("waveform.path", "Moving")
        case .still: return symbol("circle.circle", "Still")
        case nil: return symbol("circle.dotted", "No data")
        }
    }

    private func symbol(_ name: String, _ description: String, value: Double = 1, tint: NSColor? = nil) -> NSImage {
        var configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        if let tint { configuration = configuration.applying(.init(paletteColors: [tint])) }
        let image = NSImage(systemSymbolName: name, variableValue: value, accessibilityDescription: description)?
            .withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = tint == nil
        return image
    }
}
