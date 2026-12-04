import AppKit
import MotionCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct Point: Identifiable {
    let id: Double
    let accel: Double
    let gyro: Double
}

@MainActor
@Observable
final class AppModel {
    let demo: Bool
    private(set) var state: MotionState?
    private(set) var since = 0.0
    private(set) var now = Date().timeIntervalSince1970
    private(set) var tilt = 0.0
    private(set) var lean = CGSize.zero
    private(set) var history: [Point] = []
    private(set) var segments: [Segment] = []
    private(set) var recordings: [Recording] = []
    private(set) var diskUsage: Int64 = 0
    private(set) var retentionDays = 0
    private(set) var recording: ActiveRecording?
    private(set) var thresholds = Thresholds()
    private(set) var calibratingUntil: Date?
    private(set) var problem: String?
    /// False while the surface cannot be seen, so animations can pause.
    private(set) var windowVisible = false
    private(set) var panelVisible = false
    private(set) var paused = UserDefaults.standard.bool(forKey: "paused")
    private(set) var guardPhase = GuardPhase.off
    private(set) var menuText = ""
    /// Non-nil while the menu bar icon plays its short transition.
    private(set) var iconFrame: Int?
    private(set) var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .now
    var knocksEnabled = UserDefaults.standard.bool(forKey: "knocks") {
        didSet { UserDefaults.standard.set(knocksEnabled, forKey: "knocks") }
    }
    var doubleKnock = KnockAction.load("doubleKnock") {
        didSet { doubleKnock.save("doubleKnock") }
    }
    var tripleKnock = KnockAction.load("tripleKnock") {
        didSet { tripleKnock.save("tripleKnock") }
    }
    private(set) var knockThreshold = KnockDetector().threshold
    /// The latest recognised knock, shown in Settings so the sensitivity can be tried out.
    private(set) var lastKnock: (count: Int, at: Date, outcome: String)?
    private(set) var recognising = UserDefaults.standard.bool(forKey: "recognising")
    private(set) var training = false
    private(set) var report: ActivityClassifier.Report?
    private(set) var activityGuess: ActivityClassifier.Guess?
    var showsMenuTime = UserDefaults.standard.bool(forKey: "menuTime") {
        didSet {
            UserDefaults.standard.set(showsMenuTime, forKey: "menuTime")
            updateMenuText()
        }
    }
    /// The first-launch guide.
    private(set) var welcoming = false
    private(set) var welcomePage = 0
    /// True once a calibration has finished since the app started.
    private(set) var calibrated = false
    /// 0 when perfectly calm, 1 when shaking hard. Drives the animation.
    private(set) var intensity = 0.0

    static let historySeconds = 60.0

    @ObservationIgnored private var buffer: [Point] = []
    @ObservationIgnored private var monitor = GuardMonitor()
    @ObservationIgnored private let alarm = Alarm()
    @ObservationIgnored private var iconTask: Task<Void, Never>?
    @ObservationIgnored private var lastCleanup = 0.0
    @ObservationIgnored private var lastAction = Date.distantPast
    private var engine: Engine?
    private let source: SampleSource
    private var lastReading = Date.distantPast
    private var ticker: Timer?
    private var activity: NSObjectProtocol?

    /// Overrides where data is kept, for screenshots.
    private let database: String?

    init(demo: Bool, database: String? = nil) {
        self.demo = demo
        self.database = database
        source = demo ? DemoSensor() : MotionSensor()
        welcoming = database == nil && !UserDefaults.standard.bool(forKey: "welcomed")
    }

    func start() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacMotion")
        // Demo data is kept apart so it never mixes with real measurements.
        let path = database ?? folder.appendingPathComponent(demo ? "demo.db" : "motion.db").path
        guard let store = Store(path: path) else { problem = "Could not open the database."; return }
        let engine = Engine(store: store)
        self.engine = engine
        thresholds = engine.thresholds
        retentionDays = engine.retentionDays
        engine.applyRetention()
        recordings = engine.recordings()
        diskUsage = engine.diskUsage()
        engine.onReading = { [weak self] reading in Task { @MainActor in self?.receive(reading) } }
        engine.onThresholds = { [weak self] value in
            Task { @MainActor in
                if self?.calibratingUntil != nil { self?.calibrated = true }
                self?.thresholds = value
                self?.calibratingUntil = nil
            }
        }
        knockThreshold = engine.knockThreshold
        engine.onKnock = { [weak self] count in Task { @MainActor in self?.knocked(count) } }
        engine.onActivity = { [weak self] guess in
            Task { @MainActor in
                guard let self, self.recognising, !self.paused else { return }
                self.activityGuess = guess
            }
        }
        if recognising { train() }
        if !paused { startSource() }
        keepRunning(preventingSleep: false)
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    private func startSource() {
        guard let engine else { return }
        if source.start({ engine.add($0) }) {
            problem = nil
        } else {
            problem = "No motion sensor found. This app needs an Apple Silicon MacBook with an IMU."
        }
    }

    /// Keeps App Nap from slowing the measurements while the window is hidden.
    private func keepRunning(preventingSleep: Bool) {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = ProcessInfo.processInfo.beginActivity(
            options: preventingSleep ? .userInitiated : .userInitiatedAllowingIdleSystemSleep,
            reason: preventingSleep ? "Guarding this Mac" : "Recording motion")
    }

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        if value {
            if recording != nil { toggleRecording(label: "") }
            disarm()
            activityGuess = nil
            source.stop()
            engine?.interrupt()
            buffer.removeAll()
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.25)) {
            paused = value
            if value {
                state = nil
                history = []
                intensity = 0
                calibratingUntil = nil
            }
        }
        UserDefaults.standard.set(value, forKey: "paused")
        if !value { startSource() }
        updateMenuText()
        animateIcon()
        reload()
    }

    func arm() {
        if paused { setPaused(false) }
        alarm.prepare()
        monitor.arm(at: Date().timeIntervalSince1970)
        keepRunning(preventingSleep: true)
        withAnimation(.spring) { guardPhase = monitor.phase }
    }

    func disarm() {
        guard guardPhase != .off else { return }
        alarm.stop()
        monitor.disarm()
        keepRunning(preventingSleep: false)
        withAnimation(.spring) { guardPhase = monitor.phase }
    }

    func show(_ item: Tab) {
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) { tab = item }
        UserDefaults.standard.set(item.rawValue, forKey: "tab")
    }

    func setKnockThreshold(_ value: Double) {
        knockThreshold = value
        engine?.setKnockThreshold(value)
    }

    func showWelcome() {
        withAnimation(.spring) {
            welcomePage = 0
            lastKnock = nil
            welcoming = true
        }
    }

    func turnWelcome(by step: Int) {
        guard welcomePage + step < WelcomeView.pages else { return finishWelcome() }
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) {
            welcomePage = max(0, welcomePage + step)
            lastKnock = nil
        }
    }

    func finishWelcome() {
        UserDefaults.standard.set(true, forKey: "welcomed")
        withAnimation(.spring) {
            welcoming = false
            lastKnock = nil
        }
    }

    private func knocked(_ count: Int) {
        // In the guide a knock is only shown, never acted on.
        if welcoming && windowVisible && !paused {
            withAnimation(.spring) { lastKnock = (count, Date(), "Recognised") }
            return
        }
        // Knocking is ignored while guarding, and just after an action whose own sound shakes the Mac.
        guard knocksEnabled, !paused, guardPhase == .off, Date().timeIntervalSince(lastAction) > 1.5 else { return }
        lastAction = Date()
        let action = count == 2 ? doubleKnock : tripleKnock
        var outcome = action.title
        switch action.kind {
        case .nothing: break
        case .record: toggleRecording(label: "Knock recording")
        case .mute: if !SystemActions.toggleMute() { outcome = "This output cannot be muted" }
        case .displayOff: SystemActions.sleepDisplay()
        case .shortcut: SystemActions.run(shortcut: action.shortcut)
        }
        if action.kind != .nothing && action.kind != .displayOff { NSSound(named: "Tink")?.play() }
        withAnimation(.spring) { lastKnock = (count, Date(), outcome) }
        animateIcon()
    }

    /// Learns from the labelled recordings in the background.
    func train() {
        guard let engine, !training else { return }
        training = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                ActivityClassifier.train(engine.recordedActivities())
            }.value
            withAnimation(.spring) {
                report = result
                training = false
                if result.classifier == nil { activityGuess = nil }
            }
            engine.setClassifier(recognising ? result.classifier : nil)
        }
    }

    func setRecognising(_ value: Bool) {
        recognising = value
        UserDefaults.standard.set(value, forKey: "recognising")
        if value {
            train()
        } else {
            engine?.setClassifier(nil)
            withAnimation { activityGuess = nil }
        }
    }

    /// For the Now tab and the panel: what the Mac seems to be doing.
    var activityText: String? {
        guard recognising, !paused, report?.classifier != nil, state != nil else { return nil }
        guard let guess = activityGuess else { return "Activity: not sure" }
        return "Looks like: \(guess.label)"
    }

    /// Recordings changed, so what was learned may be out of date.
    private func relearn() {
        if recognising { train() }
    }

    enum Surface { case window, panel }

    func setVisible(_ surface: Surface, _ visible: Bool) {
        // Screenshots must stay current even if another window covers the app.
        let visible = visible || database != nil
        switch surface {
        case .window: if windowVisible != visible { windowVisible = visible }
        case .panel: if panelVisible != visible { panelVisible = visible }
        }
        if visible {
            now = Date().timeIntervalSince1970
            history = buffer
            reload()
        }
    }

    private var anyVisible: Bool { windowVisible || panelVisible }

    func shutdown() {
        alarm.stop()
        ticker?.invalidate()
        source.stop()
        engine?.shutdown()
    }

    private func receive(_ r: Reading) {
        // A reading that was already on its way when measuring was paused is dropped.
        guard !paused else { return }
        lastReading = Date()
        if monitor.update(r, thresholds: thresholds) { alarm.start() }
        if guardPhase != monitor.phase { withAnimation(.spring) { guardPhase = monitor.phase } }
        if let last = buffer.last, r.t - last.id > Detector.gap { buffer.removeAll() }
        buffer.append(Point(id: r.t, accel: r.accel, gyro: r.gyro))
        buffer.removeAll { r.t - $0.id > Self.historySeconds + 1 }
        // With no window to look at, only the menu bar icon needs updates.
        guard anyVisible else {
            since = r.since
            if state != r.state {
                state = r.state
                updateMenuText()
                animateIcon()
            }
            return
        }
        now = r.t
        history = buffer
        since = r.since
        tilt = r.tilt
        lean = CGSize(width: max(-1, min(1, r.gravity.x * 3)), height: max(-1, min(1, -r.gravity.y * 3)))
        let loudness = max(r.accel / thresholds.accel, r.gyro / thresholds.gyro)
        intensity = min(1, log2(1 + loudness) / 4)
        if state != r.state {
            withAnimation(.spring(duration: 0.6, bounce: 0.3)) { state = r.state }
            updateMenuText()
            animateIcon()
            reload()
        }
    }

    private func updateMenuText() {
        var text = ""
        if showsMenuTime && state != nil {
            let minutes = Int(max(0, Date().timeIntervalSince1970 - since)) / 60
            text = minutes < 1 ? "<1m" : minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
        }
        if menuText != text { menuText = text }
    }

    private func animateIcon() {
        iconTask?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { iconFrame = nil; return }
        iconTask = Task {
            for frame in 0..<6 {
                iconFrame = frame
                try? await Task.sleep(for: .milliseconds(110))
                if Task.isCancelled { return }
            }
            iconFrame = nil
        }
    }

    private func tick() {
        updateMenuText()
        if anyVisible { now = Date().timeIntervalSince1970 }
        if state != nil && Date().timeIntervalSince(lastReading) > Detector.gap {
            withAnimation { state = nil }
            intensity = 0
        }
        if let until = calibratingUntil, Date().timeIntervalSince(until) > 5 { calibratingUntil = nil }
        if anyVisible { reload() }
    }

    private func reload() {
        guard let engine else { return }
        let midnight = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        segments = engine.segments(since: midnight)
        // Counting samples gets slow with large recordings, so only do it while one is growing.
        if recording != nil { recordings = engine.recordings() }
        // Old history is removed once a day while the app stays open.
        if midnight != lastCleanup {
            if lastCleanup != 0 { engine.applyRetention() }
            lastCleanup = midnight
        }
    }

    func history(days: Int) -> [DaySummary] {
        guard let engine else { return [] }
        let from = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? .distantPast
        return History.summaries(engine.segments(since: from.timeIntervalSince1970), days: days, now: Date())
    }

    func refreshStorage() {
        guard let engine else { return }
        recordings = engine.recordings()
        diskUsage = engine.diskUsage()
    }

    /// Number of periods a shorter retention setting would delete right away.
    func periodsRemoved(byKeeping days: Int) -> Int { engine?.periods(olderThanDays: days) ?? 0 }

    func setRetention(days: Int) {
        engine?.setRetention(days: days)
        retentionDays = days
        refreshStorage()
        reload()
    }

    func deleteHistory() {
        engine?.deleteHistory()
        refreshStorage()
        withAnimation(.spring) { reload() }
    }

    func deleteAllRecordings() {
        engine?.deleteAllRecordings()
        withAnimation(.spring) { refreshStorage() }
        relearn()
        relearn()
    }

    func total(_ wanted: MotionState) -> Double {
        segments.filter { $0.state == wanted }.reduce(0) { $0 + $1.duration }
    }

    func toggleRecording(label: String) {
        guard let engine else { return }
        if recording == nil && paused { setPaused(false) }
        if recording != nil {
            engine.stopRecording()
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { recording = nil }
            relearn()
        } else {
            let new = engine.startRecording(label: label)
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { recording = new }
        }
        withAnimation(.spring) {
            reload()
            refreshStorage()
        }
    }

    func delete(_ item: Recording) {
        engine?.deleteRecording(item.id)
        withAnimation(.spring) { refreshStorage() }
    }

    func setThresholds(_ value: Thresholds) {
        thresholds = value
        engine?.setThresholds(value)
    }

    func calibrate() {
        calibratingUntil = Date().addingTimeInterval(Engine.calibrationSeconds)
        engine?.startCalibration()
    }

    func export(_ item: Recording) {
        guard let engine else { return }
        save(engine.csv(recording: item.id), as: "\(item.label.replacingOccurrences(of: "/", with: "-")).csv")
    }

    func exportDay() {
        guard let engine else { return }
        save(engine.segmentsCSV(), as: "motion-periods.csv")
    }

    private func save(_ text: String, as name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { NSAlert(error: error).runModal() }
    }
}

func formatDuration(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    if s >= 3600 { return "\(s / 3600)h \(s % 3600 / 60)m" }
    if s >= 60 { return "\(s / 60)m \(s % 60)s" }
    return "\(s)s"
}

func formatClock(_ t: Double) -> String {
    Date(timeIntervalSince1970: t).formatted(date: .omitted, time: .standard)
}
