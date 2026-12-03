import Foundation
import IOKit
import IOKit.hid

/// One averaged reading. Acceleration in g, rotation in degrees per second.
public struct Sample: Sendable {
    public var t: Double
    public var ax, ay, az: Double
    public var gx, gy, gz: Double
    /// Sharpest deviation from the recent average acceleration within this sample, in g.
    public var jolt: Double

    public init(t: Double, ax: Double, ay: Double, az: Double, gx: Double, gy: Double, gz: Double,
                jolt: Double = 0) {
        self.t = t
        self.ax = ax; self.ay = ay; self.az = az
        self.gx = gx; self.gy = gy; self.gz = gz
        self.jolt = jolt
    }
}

public protocol SampleSource: AnyObject {
    /// Starts delivering samples on a background thread. Returns false if there is no sensor.
    func start(_ handler: @escaping @Sendable (Sample) -> Void) -> Bool
    func stop()
}

/// Reads the built-in IMU of Apple Silicon MacBooks. No admin rights are needed.
///
/// The interface is undocumented by Apple; the report layout follows community
/// reverse engineering (olvvier/apple-silicon-accelerometer).
public final class MotionSensor: SampleSource, @unchecked Sendable {
    private static let vendorPage = 0xFF00
    private static let accelUsage = 3
    private static let gyroUsage = 9
    private static let reportLength = 22
    private static let reportInterval = 5000          // microseconds, about 200 Hz
    private static let outputPeriod = 0.02            // 50 Hz

    private final class Channel {
        var sum = (x: 0.0, y: 0.0, z: 0.0)
        var count = 0
        private var baseline: (x: Double, y: Double, z: Double)?
        private var peak = 0.0
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        var device: IOHIDDevice?
        deinit { buffer.deallocate() }

        /// Looks at every report, because averaging would flatten a short knock.
        func add(_ x: Double, _ y: Double, _ z: Double) {
            sum.x += x
            sum.y += y
            sum.z += z
            count += 1
            var base = baseline ?? (x, y, z)
            let dx = x - base.x, dy = y - base.y, dz = z - base.z
            peak = max(peak, (dx * dx + dy * dy + dz * dz).squareRoot())
            base = (base.x + dx * 0.05, base.y + dy * 0.05, base.z + dz * 0.05)
            baseline = base
        }

        func takeJolt() -> Double {
            defer { peak = 0 }
            return peak
        }

        func take() -> (x: Double, y: Double, z: Double)? {
            guard count > 0 else { return nil }
            let n = Double(count)
            let mean = (sum.x / n, sum.y / n, sum.z / n)
            sum = (0, 0, 0)
            count = 0
            return mean
        }
    }

    private let lock = NSLock()
    private var running = false
    private let finished = DispatchSemaphore(value: 0)

    public init() {}

    public static var isAvailable: Bool {
        var found = false
        forEachService("AppleSPUHIDDevice") { if usage(of: $0) == accelUsage { found = true } }
        return found
    }

    public func start(_ handler: @escaping @Sendable (Sample) -> Void) -> Bool {
        guard Self.isAvailable, !isRunning else { return false }
        setRunning(true)
        let ready = DispatchSemaphore(value: 0)
        var opened = false
        let thread = Thread { [self] in
            let accel = Channel(), gyro = Channel()
            opened = open(Self.accelUsage, into: accel)
            _ = open(Self.gyroUsage, into: gyro)
            ready.signal()
            guard opened else { finished.signal(); return }

            Self.configure(on: true)
            var rotation = (x: 0.0, y: 0.0, z: 0.0)
            var lastData = Date()
            while isRunning {
                autoreleasepool {
                    _ = CFRunLoopRunInMode(.defaultMode, Self.outputPeriod, false)
                    rotation = gyro.take() ?? rotation
                    if let a = accel.take() {
                        lastData = Date()
                        handler(Sample(t: lastData.timeIntervalSince1970, ax: a.x, ay: a.y, az: a.z,
                                       gx: rotation.x, gy: rotation.y, gz: rotation.z, jolt: accel.takeJolt()))
                    } else if Date().timeIntervalSince(lastData) > 2 {
                        // Sleep or another program can switch the sensor off.
                        Self.configure(on: true)
                        lastData = Date()
                    }
                }
            }
            Self.configure(on: false)
            for channel in [accel, gyro] {
                if let device = channel.device { IOHIDDeviceClose(device, 0) }
            }
            withExtendedLifetime((accel, gyro)) {}
            finished.signal()
        }
        thread.name = "motion-sensor"
        thread.qualityOfService = QualityOfService.userInitiated
        thread.start()
        ready.wait()
        if !opened { setRunning(false) }
        return opened
    }

    public func stop() {
        guard isRunning else { return }
        setRunning(false)
        _ = finished.wait(timeout: .now() + 1)
    }

    private var isRunning: Bool { lock.withLock { running } }
    private func setRunning(_ value: Bool) { lock.withLock { running = value } }

    private func open(_ wanted: Int, into channel: Channel) -> Bool {
        var result = false
        Self.forEachService("AppleSPUHIDDevice") { service in
            guard !result, Self.usage(of: service) == wanted,
                  let device = IOHIDDeviceCreate(kCFAllocatorDefault, service),
                  IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { return }
            let context = Unmanaged.passUnretained(channel).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(device, channel.buffer, 4096, { context, _, _, _, _, report, length in
                guard let context, length == MotionSensor.reportLength else { return }
                let channel = Unmanaged<Channel>.fromOpaque(context).takeUnretainedValue()
                func axis(_ offset: Int) -> Double {
                    let raw = UnsafeRawPointer(report).loadUnaligned(fromByteOffset: offset, as: Int32.self)
                    return Double(Int32(littleEndian: raw)) / 65536.0
                }
                channel.add(axis(6), axis(10), axis(14))
            }, context)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            channel.device = device
            result = true
        }
        return result
    }

    private static func configure(on: Bool) {
        forEachService("AppleSPUHIDDriver") { service in
            guard let usage = usage(of: service), usage == accelUsage || usage == gyroUsage else { return }
            let settings = ["SensorPropertyReportingState": on ? 1 : 0,
                            "SensorPropertyPowerState": on ? 1 : 0,
                            "ReportInterval": on ? reportInterval : 0]
            for (key, value) in settings {
                IORegistryEntrySetCFProperty(service, key as CFString, value as CFNumber)
            }
        }
    }

    private static func usage(of service: io_service_t) -> Int? {
        func number(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        guard number("PrimaryUsagePage") == vendorPage else { return nil }
        return number("PrimaryUsage")
    }

    private static func forEachService(_ className: String, _ body: (io_service_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            body(service)
            IOObjectRelease(service)
        }
    }
}

/// Fake readings that alternate between still and moving, for demos.
public final class DemoSensor: SampleSource, @unchecked Sendable {
    private var timer: DispatchSourceTimer?

    public init() {}

    public func start(_ handler: @escaping @Sendable (Sample) -> Void) -> Bool {
        let started = Date()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "demo-sensor"))
        timer.schedule(deadline: .now(), repeating: 0.02)
        timer.setEventHandler {
            let now = Date()
            let elapsed = now.timeIntervalSince(started)
            let moving = elapsed.truncatingRemainder(dividingBy: 16) >= 9
            let a = moving ? 0.045 : 0.0012, g = moving ? 7.0 : 0.12
            func noise(_ s: Double) -> Double { Double.random(in: -s...s) * 1.7 }
            // A double knock during each quiet phase.
            let phase = elapsed.truncatingRemainder(dividingBy: 16)
            let knock = [4.0, 4.3].contains { phase >= $0 && phase < $0 + 0.02 }
            handler(Sample(t: now.timeIntervalSince1970,
                           ax: 0.06 * sin(elapsed / 12) + noise(a), ay: 0.04 * cos(elapsed / 15) + noise(a),
                           az: -0.99 + noise(a), gx: noise(g), gy: noise(g), gz: noise(g),
                           jolt: knock ? 0.08 : moving ? a * 1.5 : a))
        }
        timer.resume()
        self.timer = timer
        return true
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }
}
