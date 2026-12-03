import XCTest
@testable import MotionCore

final class MotionCoreTests: XCTestCase {
    private func feed(_ detector: inout Detector, from: Double, seconds: Double, shake: Double) -> [Reading] {
        (0..<Int(seconds * 50)).compactMap { i in
            let wobble = i % 2 == 0 ? shake : -shake
            return detector.add(Sample(t: from + Double(i) * 0.02, ax: wobble, ay: 0, az: -1, gx: 0.3, gy: 0, gz: 0))
        }
    }

    func testStillThenMovingThenStill() {
        var detector = Detector()
        XCTAssertEqual(feed(&detector, from: 0, seconds: 3, shake: 0.001).last?.state, .still)
        XCTAssertEqual(feed(&detector, from: 3, seconds: 2, shake: 0.05).last?.state, .moving)
        // Stays "moving" briefly after the shaking ends, then settles.
        XCTAssertEqual(feed(&detector, from: 5, seconds: 1.5, shake: 0.001).last?.state, .moving)
        XCTAssertEqual(feed(&detector, from: 6.5, seconds: 3, shake: 0.001).last?.state, .still)
    }

    func testGapStartsAFreshState() {
        var detector = Detector()
        _ = feed(&detector, from: 0, seconds: 3, shake: 0.001)
        XCTAssertEqual(feed(&detector, from: 100, seconds: 2, shake: 0.001).first?.since ?? 0, 100, accuracy: 1.1)
    }

    func testTiltOfFlatMacIsZero() {
        var detector = Detector()
        XCTAssertEqual(feed(&detector, from: 0, seconds: 2, shake: 0).last!.tilt, 0, accuracy: 0.01)
    }

    func testEngineStoresSegmentsAndRecordings() throws {
        let store = try XCTUnwrap(Store(path: ":memory:"))
        let engine = Engine(store: store)
        let recording = engine.startRecording(label: "  desk  ")
        for i in 0..<300 {
            engine.add(Sample(t: 1000 + Double(i) * 0.02, ax: 0, ay: 0, az: -1, gx: 0, gy: 0, gz: 0))
        }
        engine.stopRecording()
        XCTAssertEqual(engine.segments(since: 0).map(\.state), [.still])
        XCTAssertEqual(engine.recordings().first?.label, "desk")
        XCTAssertEqual(engine.recordings().first?.samples, 300)
        XCTAssertEqual(engine.csv(recording: recording.id).split(separator: "\n").count, 301)
        engine.deleteRecording(recording.id)
        XCTAssertTrue(engine.recordings().isEmpty)
    }

    func testInterruptSplitsPeriods() throws {
        let engine = Engine(store: try XCTUnwrap(Store(path: ":memory:")))
        func still(from: Double) {
            for i in 0..<100 {
                engine.add(Sample(t: from + Double(i) * 0.02, ax: 0, ay: 0, az: -1, gx: 0, gy: 0, gz: 0))
            }
        }
        still(from: 10)
        engine.interrupt()
        still(from: 13)
        let segments = engine.segments(since: 0)
        XCTAssertEqual(segments.count, 2)
        XCTAssertLessThan(segments[0].end, 13)
    }

    private func armedGuard(_ detector: inout Detector) -> GuardMonitor {
        var monitor = GuardMonitor()
        monitor.arm(at: 0)
        for reading in feed(&detector, from: 0, seconds: 7, shake: 0.001) {
            _ = monitor.update(reading, thresholds: detector.thresholds)
        }
        return monitor
    }

    private func alarms(_ monitor: inout GuardMonitor, _ readings: [Reading]) -> Int {
        readings.filter { monitor.update($0, thresholds: Thresholds()) }.count
    }

    func testGuardIgnoresOneKnockButNotShaking() {
        var detector = Detector()
        var monitor = armedGuard(&detector)
        XCTAssertEqual(monitor.phase, .armed)
        let knock = feed(&detector, from: 7, seconds: 0.1, shake: 0.08)
            + feed(&detector, from: 7.1, seconds: 3, shake: 0.001)
        XCTAssertEqual(alarms(&monitor, knock), 0)
        XCTAssertEqual(alarms(&monitor, feed(&detector, from: 10.1, seconds: 4, shake: 0.05)), 1)
        XCTAssertEqual(monitor.phase, .triggered)
    }

    func testGuardNoticesSlowTilt() {
        var detector = Detector()
        var monitor = armedGuard(&detector)
        let tilted = (0..<150).compactMap { i in
            detector.add(Sample(t: 7 + Double(i) * 0.02, ax: 0.12, ay: 0, az: -0.993, gx: 0, gy: 0, gz: 0))
        }
        XCTAssertGreaterThan(alarms(&monitor, tilted), 0)
    }

    func testRetentionRemovesOnlyOldHistory() throws {
        let store = try XCTUnwrap(Store(path: ":memory:"))
        let old = store.addSegment(.still, at: 1000)
        store.extendSegment(old, to: 2000)
        let recent = store.addSegment(.moving, at: 10 * 86400)
        store.extendSegment(recent, to: 10 * 86400 + 60)
        let engine = Engine(store: store)
        engine.applyRetention(now: 11 * 86400)
        XCTAssertEqual(engine.segments(since: 0).count, 2, "keeping forever deletes nothing")
        XCTAssertEqual(engine.periods(olderThanDays: 5, now: 11 * 86400), 1)
        engine.setRetention(days: 100_000)
        XCTAssertEqual(engine.segments(since: 0).count, 2)
        engine.setRetention(days: 5)
        XCTAssertEqual(engine.segments(since: 0).count, 0, "both are older than 5 days before the real now")
    }

    func testDeletingAllRecordingsKeepsTheActiveOne() throws {
        let engine = Engine(store: try XCTUnwrap(Store(path: ":memory:")))
        _ = engine.startRecording(label: "a")
        engine.stopRecording()
        let active = engine.startRecording(label: "b")
        engine.deleteAllRecordings()
        XCTAssertEqual(engine.recordings().map(\.id), [active.id])
    }

    /// Feeds 6 s of samples at 50 Hz with short jolts at the given times.
    private func knockPatterns(at times: [Double], rumble: Double = 0.001) -> [Int] {
        var detector = KnockDetector()
        return (0..<300).compactMap { i in
            let t = Double(i) * 0.02
            let hit = times.contains { t >= $0 - 0.001 && t < $0 + 0.019 }
            return detector.add(t: t, jolt: hit ? 0.1 : rumble)
        }
    }

    func testDoubleAndTripleKnock() {
        XCTAssertEqual(knockPatterns(at: [2.0, 2.3]), [2])
        XCTAssertEqual(knockPatterns(at: [2.0, 2.3, 2.6]), [3])
    }

    func testSingleKnockTypingAndShakingAreIgnored() {
        XCTAssertEqual(knockPatterns(at: [2.0]), [])
        XCTAssertEqual(knockPatterns(at: [1, 1.2, 1.36, 1.6, 1.8, 2.1, 2.3, 2.5]), [], "typing")
        XCTAssertEqual(knockPatterns(at: [2.0, 2.3], rumble: 0.02), [], "knocks inside rumble")
        XCTAssertEqual(knockPatterns(at: (0..<30).map { 2 + Double($0) * 0.02 }), [], "one long shake")
        XCTAssertEqual(knockPatterns(at: [2.0, 3.2]), [], "too far apart")
    }

    func testHistorySplitsAcrossMidnightAndHours() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let midnight = 20_000.0 * 86400
        let segments = [
            Segment(id: 1, state: .moving, start: midnight - 600, end: midnight + 300),
            Segment(id: 2, state: .still, start: midnight + 3000, end: midnight + 4000),
        ]
        let days = History.summaries(segments, days: 2, now: Date(timeIntervalSince1970: midnight + 7200),
                                     calendar: calendar)
        XCTAssertEqual(days.map(\.moving), [600, 300])
        XCTAssertEqual(days.map(\.still), [0, 1000])
        XCTAssertEqual(days[0].movingByHour[23], 600)
        XCTAssertEqual(days[1].measuredByHour[0], 900)
        XCTAssertEqual(days[1].measuredByHour[1], 400)
    }

    /// Synthetic activities that differ in strength and rhythm.
    private func recorded(_ id: Int64, _ label: String, strength: Double, hertz: Double) -> Activity.Recorded {
        var generator = SeededGenerator(state: UInt64(id) &* 977)
        let samples = (0..<2500).map { i in
            let t = Double(id) * 1000 + Double(i) * 0.02
            let wave = strength * sin(2 * .pi * hertz * t)
            func noise() -> Double { Double.random(in: -strength...strength, using: &generator) * 0.3 }
            return Sample(t: t, ax: wave + noise(), ay: noise(), az: -1 + noise(),
                          gx: noise() * 100, gy: noise() * 100, gz: noise() * 100)
        }
        return Activity.Recorded(recording: id, label: label, samples: samples)
    }

    func testActivityClassifierLearnsFromRecordings() throws {
        let report = ActivityClassifier.train([
            recorded(1, "Typing", strength: 0.01, hertz: 6), recorded(2, "typing ", strength: 0.011, hertz: 6),
            recorded(3, "Carrying", strength: 0.12, hertz: 1.8), recorded(4, "Carrying", strength: 0.11, hertz: 1.8),
            recorded(5, "Untitled", strength: 0.5, hertz: 1),
        ])
        let classifier = try XCTUnwrap(report.classifier)
        XCTAssertEqual(classifier.labels.count, 2)
        XCTAssertGreaterThan(try XCTUnwrap(report.accuracy), 0.9)
        var tracker = ActivityTracker(classifier: classifier)
        var last: ActivityClassifier.Guess?
        for sample in recorded(9, "x", strength: 0.115, hertz: 1.8).samples {
            if let news = tracker.add(sample) { last = news }
        }
        XCTAssertEqual(last?.label, "Carrying")
        let unlike = recorded(10, "x", strength: 8, hertz: 20).samples.prefix(100)
        XCTAssertNil(classifier.classify(Activity.features(Array(unlike))), "nothing like the training data")
    }

    func testActivityNeedsTwoLabelsAndSecondRecordingsForAccuracy() {
        let one = ActivityClassifier.train([recorded(1, "Typing", strength: 0.01, hertz: 6)])
        XCTAssertNil(one.classifier)
        XCTAssertEqual(one.collected.map(\.label), ["Typing"])
        let two = ActivityClassifier.train([recorded(1, "Typing", strength: 0.01, hertz: 6),
                                            recorded(2, "Carrying", strength: 0.1, hertz: 2)])
        XCTAssertNotNil(two.classifier)
        XCTAssertNil(two.accuracy)
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
