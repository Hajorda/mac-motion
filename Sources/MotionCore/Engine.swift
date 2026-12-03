import Foundation

public struct ActiveRecording: Equatable, Sendable {
    public let id: Int64
    public let label: String
    public let start: Double
}

/// Connects detector and storage. All work happens on a private queue.
public final class Engine: @unchecked Sendable {
    public static let calibrationSeconds = 5.0

    private let queue = DispatchQueue(label: "motion-engine")
    private let store: Store
    private var detector: Detector
    private var segment: (id: Int64, state: MotionState, since: Double)?
    private var recording: ActiveRecording?
    private var calibration: (until: Double?, peakAccel: Double, peakGyro: Double)?
    private var lastCommit = 0.0

    /// Called on the engine queue for every new reading (about 4 per second).
    public var onReading: (@Sendable (Reading) -> Void)?
    /// Called on the engine queue when thresholds change or calibration ends.
    public var onThresholds: (@Sendable (Thresholds) -> Void)?

    public init(store: Store) {
        self.store = store
        let defaults = Thresholds()
        detector = Detector(thresholds: Thresholds(accel: store.setting("accel") ?? defaults.accel,
                                                   gyro: store.setting("gyro") ?? defaults.gyro))
        store.begin()
    }

    public func add(_ sample: Sample) {
        queue.async { self.process(sample) }
    }

    /// Ends the current period, for example when measuring is paused.
    public func interrupt() {
        queue.async {
            self.detector.reset()
            self.segment = nil
            self.calibration = nil
            self.flush()
        }
    }

    private func process(_ sample: Sample) {
        if let recording { store.add(sample, to: recording.id) }
        if let reading = detector.add(sample) {
            if let current = segment, current.state == reading.state, current.since == reading.since {
                store.extendSegment(current.id, to: reading.t)
            } else {
                segment = (store.addSegment(reading.state, at: reading.since), reading.state, reading.since)
                store.extendSegment(segment!.id, to: reading.t)
            }
            calibrate(with: reading)
            onReading?(reading)
        }
        if sample.t - lastCommit >= 1 {
            flush()
            lastCommit = sample.t
        }
    }

    private func flush() {
        store.commit()
        store.begin()
    }

    public var thresholds: Thresholds { queue.sync { detector.thresholds } }

    public func setThresholds(_ value: Thresholds) {
        queue.async { self.apply(value) }
    }

    private func apply(_ value: Thresholds) {
        detector.thresholds = value
        store.set("accel", value.accel)
        store.set("gyro", value.gyro)
        flush()
        onThresholds?(value)
    }

    public func startCalibration() {
        queue.async { self.calibration = (nil, 0, 0) }
    }

    private func calibrate(with reading: Reading) {
        guard var c = calibration else { return }
        let until = c.until ?? reading.t + Self.calibrationSeconds
        c = (until, max(c.peakAccel, reading.accel), max(c.peakGyro, reading.gyro))
        calibration = c
        if reading.t >= until {
            calibration = nil
            apply(Thresholds(accel: max(0.004, c.peakAccel * 2.5), gyro: max(0.4, c.peakGyro * 2.5)))
        }
    }

    public func startRecording(label: String) -> ActiveRecording {
        queue.sync {
            if let recording { return recording }
            let trimmed = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
            let name = trimmed.isEmpty ? "Untitled" : trimmed
            let now = Date().timeIntervalSince1970
            let new = ActiveRecording(id: store.startRecording(label: name, at: now), label: name, start: now)
            recording = new
            flush()
            return new
        }
    }

    public func stopRecording() {
        queue.sync {
            guard let recording else { return }
            store.stopRecording(recording.id, at: Date().timeIntervalSince1970)
            self.recording = nil
            flush()
        }
    }

    public func segments(since: Double) -> [Segment] { queue.sync { store.segments(since: since) } }
    public func recordings() -> [Recording] { queue.sync { store.recordings() } }
    public func csv(recording id: Int64) -> String { queue.sync { store.csv(recording: id) } }
    public func segmentsCSV() -> String { queue.sync { store.segmentsCSV() } }

    public func deleteRecording(_ id: Int64) {
        queue.sync {
            guard recording?.id != id else { return }
            store.deleteRecording(id)
            flush()
        }
    }

    public func shutdown() {
        stopRecording()
        queue.sync { store.commit() }
    }
}
