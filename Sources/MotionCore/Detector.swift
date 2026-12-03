import Foundation

public enum MotionState: String, Sendable {
    case still, moving
}

public struct Thresholds: Equatable, Sendable {
    public var accel: Double   // g
    public var gyro: Double    // degrees per second

    public init(accel: Double = 0.008, gyro: Double = 1.0) {
        self.accel = min(max(accel, 0.001), 0.5)
        self.gyro = min(max(gyro, 0.1), 50)
    }
}

public struct Reading: Sendable {
    public let t: Double
    public let accel: Double      // vibration over the window, g
    public let gyro: Double       // rotation change over the window, deg/s
    public let state: MotionState
    public let since: Double
    public let gravity: (x: Double, y: Double, z: Double)

    /// Angle between the Mac's base and a level surface, in degrees.
    public var tilt: Double {
        let norm = (gravity.x * gravity.x + gravity.y * gravity.y + gravity.z * gravity.z).squareRoot()
        guard norm > 0 else { return 0 }
        return acos(min(1, abs(gravity.z) / norm)) * 180 / .pi
    }
}

/// Turns raw samples into "still" or "moving", with hysteresis so it does not flicker.
public struct Detector {
    public static let window = 1.0
    public static let hop = 0.25
    public static let calmNeeded = 2.0
    public static let gap = 3.0

    public var thresholds: Thresholds
    private var samples: [Sample] = []
    private var state: MotionState?
    private var since = 0.0
    private var calmFrom: Double?
    private var nextEvaluation = 0.0

    public init(thresholds: Thresholds = Thresholds()) {
        self.thresholds = thresholds
    }

    public mutating func reset() {
        samples.removeAll()
        state = nil
        calmFrom = nil
        nextEvaluation = 0
    }

    public mutating func add(_ sample: Sample) -> Reading? {
        // A long silence (sleep, quit) must not be counted as still or moving.
        if let last = samples.last, sample.t - last.t > Self.gap || sample.t < last.t { reset() }
        samples.append(sample)
        samples.removeAll { sample.t - $0.t > Self.window }
        guard sample.t >= nextEvaluation, sample.t - samples[0].t >= Self.window * 0.8 else { return nil }
        nextEvaluation = sample.t + Self.hop

        let accel = spread(\.ax, \.ay, \.az)
        let gyro = spread(\.gx, \.gy, \.gz)
        let loud = accel > thresholds.accel || gyro > thresholds.gyro
        let calm = accel < thresholds.accel * 0.7 && gyro < thresholds.gyro * 0.7

        var new = state ?? (loud ? .moving : .still)
        if loud {
            new = .moving
            calmFrom = nil
        } else if state == .moving && calm {
            let from = calmFrom ?? sample.t
            calmFrom = from
            if sample.t - from >= Self.calmNeeded { new = .still; calmFrom = nil }
        } else {
            calmFrom = nil
        }
        if new != state { state = new; since = sample.t }

        return Reading(t: sample.t, accel: accel, gyro: gyro, state: new, since: since,
                       gravity: (mean(\.ax), mean(\.ay), mean(\.az)))
    }

    private func mean(_ key: KeyPath<Sample, Double>) -> Double {
        samples.reduce(0) { $0 + $1[keyPath: key] } / Double(samples.count)
    }

    /// Combined standard deviation of three axes; removes gravity and gyro bias.
    private func spread(_ keys: KeyPath<Sample, Double>...) -> Double {
        keys.reduce(0.0) { total, key in
            let m = mean(key)
            return total + samples.reduce(0) { $0 + pow($1[keyPath: key] - m, 2) } / Double(samples.count)
        }.squareRoot()
    }
}
