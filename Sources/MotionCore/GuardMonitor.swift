import Foundation

public enum GuardPhase: Equatable, Sendable {
    case off
    case arming(until: Double)
    case armed
    case triggered
}

/// Decides when an armed Mac has been disturbed. A single tap on the desk is ignored;
/// lifting or tilting the Mac, or shaking it for a while, is not.
public struct GuardMonitor: Sendable {
    public static let armingDelay = 5.0
    public static let tiltLimit = 4.0        // degrees away from where it was armed
    /// A single knock stays in the one-second window for about four readings.
    public static let loudReadings = 7

    public private(set) var phase = GuardPhase.off
    private var baseline = (x: 0.0, y: 0.0, z: -1.0)
    private var loud = 0

    public init() {}

    public mutating func arm(at now: Double) {
        phase = .arming(until: now + Self.armingDelay)
        loud = 0
    }

    public mutating func disarm() {
        phase = .off
    }

    /// Returns true exactly once, when the alarm goes off.
    public mutating func update(_ reading: Reading, thresholds: Thresholds) -> Bool {
        let isLoud = reading.accel > thresholds.accel || reading.gyro > thresholds.gyro
        switch phase {
        case .off, .triggered:
            return false
        case .arming(let until):
            // Wait until the Mac has been put down before taking the reference position.
            if reading.t >= until && !isLoud {
                baseline = reading.gravity
                phase = .armed
            }
            return false
        case .armed:
            loud = isLoud ? loud + 1 : 0
            guard loud >= Self.loudReadings || angle(to: reading.gravity) > Self.tiltLimit else { return false }
            phase = .triggered
            return true
        }
    }

    private func angle(to g: (x: Double, y: Double, z: Double)) -> Double {
        let dot = baseline.x * g.x + baseline.y * g.y + baseline.z * g.z
        let norms = (baseline.x * baseline.x + baseline.y * baseline.y + baseline.z * baseline.z).squareRoot()
            * (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot()
        guard norms > 0 else { return 0 }
        return acos(max(-1, min(1, dot / norms))) * 180 / .pi
    }
}
