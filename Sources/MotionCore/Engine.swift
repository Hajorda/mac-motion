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
    private var knocks: KnockDetector
    private var tracker: ActivityTracker?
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
        knocks = KnockDetector(threshold: store.setting("knock") ?? KnockDetector().threshold)
        store.begin()
    }

    /// Called on the engine queue with 2 or 3 when a double or triple knock is recognised.
    public var onKnock: (@Sendable (Int) -> Void)?

    public var knockThreshold: Double { queue.sync { knocks.threshold } }

    public func setKnockThreshold(_ value: Double) {
        queue.async {
            self.knocks.threshold = min(max(value, 0.008), 0.3)
            self.store.set("knock", self.knocks.threshold)
        }
    }

    /// Called on the engine queue once a second while recognising; nil means unsure.
    public var onActivity: (@Sendable (ActivityClassifier.Guess?) -> Void)?

    public func setClassifier(_ classifier: ActivityClassifier?) {
        queue.async { self.tracker = classifier.map { ActivityTracker(classifier: $0) } }
    }

    /// Finished recordings with their samples, at most ten minutes of each.
    public func recordedActivities() -> [Activity.Recorded] {
        let ids = queue.sync { store.recordings().filter { $0.end != nil && $0.id != recording?.id } }
        // One recording at a time, so live samples are not held up for long.
        return ids.map { item in
            Activity.Recorded(recording: item.id, label: item.label,
                              samples: queue.sync { store.samples(of: item.id, limit: 30_000) })
        }
    }

    public func add(_ sample: Sample) {
        queue.async { self.process(sample) }
    }

    /// Ends the current period, for example when measuring is paused.
    public func interrupt() {
        queue.async {
            self.detector.reset()
            self.knocks.reset()
            self.tracker?.reset()
            self.segment = nil
            self.calibration = nil
            self.flush()
        }
    }

    private func process(_ sample: Sample) {
        if let recording { store.add(sample, to: recording.id) }
        if let count = knocks.add(t: sample.t, jolt: sample.jolt) { onKnock?(count) }
        if let news = tracker?.add(sample) { onActivity?(news) }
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

    // MARK: Storage

    public func diskUsage() -> Int64 { queue.sync { store.diskUsage() } }

    /// Days of still/moving history to keep. Zero keeps everything.
    public var retentionDays: Int { queue.sync { Int(store.setting("retentionDays") ?? 0) } }

    public func periods(olderThanDays days: Int, now: Double = Date().timeIntervalSince1970) -> Int {
        days > 0 ? queue.sync { store.countSegments(endingBefore: now - Double(days) * 86400) } : 0
    }

    public func setRetention(days: Int) {
        queue.sync {
            store.set("retentionDays", Double(days))
            flush()
        }
        applyRetention()
    }

    public func applyRetention(now: Double = Date().timeIntervalSince1970) {
        let days = retentionDays
        guard days > 0 else { return }
        queue.sync { prune(before: now - Double(days) * 86400) }
    }

    public func deleteHistory() {
        queue.sync {
            segment = nil
            detector.reset()
            prune(before: .greatestFiniteMagnitude)
        }
    }

    public func deleteAllRecordings() {
        queue.sync {
            store.deleteRecordings(keeping: recording?.id)
            reclaim()
        }
    }

    private func prune(before t: Double) {
        guard store.countSegments(endingBefore: t) > 0 else { return }
        store.deleteSegments(endingBefore: t)
        reclaim()
    }

    private func reclaim() {
        store.commit()
        store.compact()
        store.begin()
    }

    public func shutdown() {
        stopRecording()
        queue.sync { store.commit() }
    }
}
