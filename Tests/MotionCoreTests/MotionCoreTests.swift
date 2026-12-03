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
}
