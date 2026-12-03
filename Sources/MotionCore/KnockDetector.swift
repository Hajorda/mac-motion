import Foundation

/// Recognises a deliberate double or triple knock on the Mac or the desk next to it.
///
/// A knock is a very short jolt. To keep typing and shaking out, a pattern only counts
/// when it has quiet before and after it, and quiet between its knocks.
public struct KnockDetector: Sendable {
    public static let quietBefore = 0.7
    public static let minimumSpacing = 0.12
    public static let maximumSpacing = 0.6
    private static let longestKnock = 0.15
    private static let mergeWindow = 0.08

    public var threshold: Double       // g

    private var onsets: [Double] = []
    private var valid = true
    private var burstStart = 0.0
    private var lastLoud = -Double.infinity
    private var lastSample: Double?
    private var samples = 0
    private var noisy = 0

    public init(threshold: Double = 0.03) {
        self.threshold = threshold
    }

    public mutating func reset() {
        self = KnockDetector(threshold: threshold)
    }

    /// Returns 2 or 3 once a double or triple knock is complete.
    public mutating func add(t: Double, jolt: Double) -> Int? {
        if let last = lastSample, t - last > 1 || t < last { reset() }
        lastSample = t
        var result: Int?
        if let lastOnset = onsets.last, t - lastOnset > Self.maximumSpacing, t - lastLoud > Self.mergeWindow {
            result = finish()
        }
        if jolt > threshold {
            if t - lastLoud > Self.mergeWindow {
                if onsets.isEmpty {
                    valid = t - lastLoud >= Self.quietBefore
                    samples = 0
                    noisy = 0
                } else if t - onsets[onsets.count - 1] < Self.minimumSpacing {
                    valid = false
                }
                onsets.append(t)
                burstStart = t
            } else if t - burstStart > Self.longestKnock {
                valid = false
            }
            lastLoud = t
        } else if !onsets.isEmpty {
            // Rumble between the knocks means it is not a clean pattern.
            samples += 1
            if jolt > threshold * 0.4 { noisy += 1 }
        }
        return result
    }

    private mutating func finish() -> Int? {
        defer { onsets.removeAll() }
        let clean = valid && Double(noisy) <= Double(max(1, samples)) * 0.35
        return clean && (2...3).contains(onsets.count) ? onsets.count : nil
    }
}
