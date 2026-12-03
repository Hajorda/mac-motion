import Foundation

/// Recognises what the Mac is being used for, learned from the person's own labelled recordings.
///
/// Two-second windows are turned into a few numbers (strength, rhythm and position of the
/// movement) and compared with the nearest recorded windows. It is small enough to train
/// in a moment on the Mac itself.
public enum Activity {
    public static let windowSeconds = 2.0
    public static let stepSeconds = 1.0
    /// The start and end of a recording are mostly the hand reaching for the button.
    public static let trimSeconds = 2.0
    public static let windowsNeeded = 30

    public struct Recorded: Sendable {
        public let recording: Int64
        public let label: String
        public let samples: [Sample]

        public init(recording: Int64, label: String, samples: [Sample]) {
            self.recording = recording
            self.label = label
            self.samples = samples
        }
    }

    public struct Example: Sendable {
        public let recording: Int64
        public let label: String
        public let features: [Double]
    }

    public static func key(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func features(_ window: [Sample]) -> [Double] {
        let n = Double(window.count)
        guard window.count > 8 else { return [] }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / n }
        func deviation(_ v: [Double]) -> Double {
            let m = mean(v)
            return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / n).squareRoot()
        }
        // Strengths span several orders of magnitude, so compare them on a log scale.
        func level(_ x: Double) -> Double { log10(x + 1e-4) }

        let axes = [window.map(\.ax), window.map(\.ay), window.map(\.az)]
        let rotation = [window.map(\.gx), window.map(\.gy), window.map(\.gz)]
        var result = axes.map { level(deviation($0)) } + rotation.map { level(deviation($0) / 100) }
        result += axes.map { mean($0) }                        // how the Mac is held
        let magnitude = window.map { ($0.ax * $0.ax + $0.ay * $0.ay + $0.az * $0.az).squareRoot() }
        let steps = zip(magnitude.dropFirst(), magnitude).map { $0 - $1 }
        result.append(level((steps.reduce(0) { $0 + $1 * $1 } / Double(steps.count)).squareRoot()))
        result.append(level(steps.map(abs).max() ?? 0))

        // Rhythm: how the movement's energy is spread over frequencies.
        let centred = magnitude.map { $0 - mean(magnitude) }
        let duration = max(0.1, window[window.count - 1].t - window[0].t)
        let rate = (n - 1) / duration
        var bands = [0.0, 0.0, 0.0, 0.0]
        for k in 1..<(window.count / 2) {
            var re = 0.0, im = 0.0
            for (i, x) in centred.enumerated() {
                let angle = 2 * Double.pi * Double(k) * Double(i) / n
                re += x * cos(angle)
                im -= x * sin(angle)
            }
            let frequency = Double(k) * rate / n
            let band = frequency < 3 ? 0 : frequency < 8 ? 1 : frequency < 15 ? 2 : 3
            bands[band] += re * re + im * im
        }
        let total = max(bands.reduce(0, +), 1e-12)
        return result + bands.map { $0 / total }
    }

    /// Cuts a recording into overlapping windows, never across a gap.
    public static func examples(from recorded: Recorded) -> [Example] {
        guard let first = recorded.samples.first?.t, let last = recorded.samples.last?.t else { return [] }
        let usable = recorded.samples.filter { $0.t >= first + trimSeconds && $0.t <= last - trimSeconds }
        var result: [Example] = []
        var window = WindowBuffer()
        for sample in usable {
            if let samples = window.add(sample) {
                let values = features(samples)
                if !values.isEmpty {
                    result.append(Example(recording: recorded.recording, label: recorded.label, features: values))
                }
            }
        }
        return result
    }
}

/// Collects samples and hands out a full window once per step.
public struct WindowBuffer: Sendable {
    private var samples: [Sample] = []
    private var next: Double?

    public init() {}

    public mutating func reset() {
        samples.removeAll()
        next = nil
    }

    public mutating func add(_ sample: Sample) -> [Sample]? {
        if let last = samples.last, sample.t - last.t > 0.5 || sample.t < last.t { reset() }
        samples.append(sample)
        samples.removeAll { sample.t - $0.t > Activity.windowSeconds }
        let due = next ?? sample.t + Activity.windowSeconds * 0.95
        next = due
        guard sample.t >= due else { return nil }
        next = sample.t + Activity.stepSeconds
        return samples
    }
}

public struct ActivityClassifier: Sendable {
    public struct Guess: Equatable, Sendable {
        public let label: String
        public let confidence: Double
    }

    public struct Report: Sendable {
        /// Seconds of usable data per activity, for activities with too little too.
        public let collected: [(label: String, seconds: Int)]
        /// Share of windows recognised correctly when their whole recording was held back.
        /// Nil until every activity has at least two recordings.
        public let accuracy: Double?
        public let classifier: ActivityClassifier?
    }

    private static let neighbours = 7
    private static let perLabel = 600

    public let labels: [String]
    private let mean: [Double]
    private let scale: [Double]
    private let points: [(label: String, values: [Double])]
    private let farthest: Double

    /// Needs at least two activities with enough data.
    public init?(examples: [Activity.Example]) {
        let groups = Dictionary(grouping: examples) { Activity.key($0.label) }
            .filter { $0.value.count >= Activity.windowsNeeded }
        guard groups.count >= 2, let size = examples.first?.features.count else { return nil }
        // The same amount per activity, spread evenly, so a long recording does not win by size.
        let chosen = groups.values.flatMap { group -> [Activity.Example] in
            let stride = Double(group.count) / Double(min(group.count, Self.perLabel))
            return (0..<min(group.count, Self.perLabel)).map { group[Int(Double($0) * stride)] }
        }
        let n = Double(chosen.count)
        let mean = (0..<size).map { i in chosen.reduce(0) { $0 + $1.features[i] } / n }
        // The floor stops a feature that barely varies from dominating after scaling.
        let scale = (0..<size).map { i in
            max(0.05, (chosen.reduce(0) { $0 + pow($1.features[i] - mean[i], 2) } / n).squareRoot())
        }
        let points = chosen.map { example in
            (label: example.label, values: (0..<size).map { (example.features[$0] - mean[$0]) / scale[$0] })
        }
        self.mean = mean
        self.scale = scale
        self.points = points
        labels = groups.values.compactMap { $0.first?.label }.sorted()
        // A window much farther from everything than the training data is from itself is "unsure".
        let gaps = stride(from: 0, to: points.count, by: max(1, points.count / 150)).map { i in
            points.indices.filter { $0 != i }.map { Self.distance(points[i].values, points[$0].values) }.min() ?? 0
        }.sorted()
        farthest = max(2, (gaps.isEmpty ? 0 : gaps[Int(Double(gaps.count - 1) * 0.98)]) * 3)
    }

    private static func distance(_ a: [Double], _ b: [Double]) -> Double {
        var sum = 0.0
        for i in 0..<min(a.count, b.count) { sum += (a[i] - b[i]) * (a[i] - b[i]) }
        return sum.squareRoot()
    }

    /// Nil when the window looks like nothing that was recorded.
    public func classify(_ features: [Double]) -> Guess? {
        guard features.count == mean.count else { return nil }
        let values = (0..<mean.count).map { (features[$0] - mean[$0]) / scale[$0] }
        let nearest = points.map { (label: $0.label, distance: Self.distance(values, $0.values)) }
            .sorted { $0.distance < $1.distance }
            .prefix(Self.neighbours)
        guard let closest = nearest.first, closest.distance <= farthest else { return nil }
        var votes: [String: Double] = [:]
        for n in nearest { votes[Activity.key(n.label), default: 0] += 1 / (n.distance + 0.1) }
        guard let best = votes.max(by: { $0.value < $1.value }),
              let label = nearest.first(where: { Activity.key($0.label) == best.key })?.label else { return nil }
        return Guess(label: label, confidence: best.value / votes.values.reduce(0, +))
    }

    public static func train(_ recorded: [Activity.Recorded]) -> Report {
        let usable = recorded.filter { !["", "untitled", "knock recording"].contains(Activity.key($0.label)) }
        let examples = usable.flatMap(Activity.examples)
        let byLabel = Dictionary(grouping: examples) { Activity.key($0.label) }
        let names = Dictionary(usable.map { (Activity.key($0.label), $0.label) }, uniquingKeysWith: { a, _ in a })
        let collected = names.map { key, name in
            (label: name, seconds: Int(Double(byLabel[key]?.count ?? 0) * Activity.stepSeconds))
        }.sorted { $0.label < $1.label }
        let classifier = ActivityClassifier(examples: examples)
        return Report(collected: collected, accuracy: classifier.flatMap { evaluate(examples, labels: $0.labels) },
                      classifier: classifier)
    }

    private static func evaluate(_ examples: [Activity.Example], labels: [String]) -> Double? {
        let keys = Set(labels.map(Activity.key))
        let relevant = examples.filter { keys.contains(Activity.key($0.label)) }
        let recordings = Dictionary(grouping: relevant) { Activity.key($0.label) }
            .mapValues { Set($0.map(\.recording)) }
        guard recordings.values.allSatisfy({ $0.count >= 2 }) else { return nil }
        var right = 0, total = 0
        // Windows overlap, so testing inside one recording would flatter the result.
        for held in Set(relevant.map(\.recording)).sorted().prefix(12) {
            guard let model = ActivityClassifier(examples: relevant.filter { $0.recording != held }) else { continue }
            let test = relevant.filter { $0.recording == held }
            for example in stride(from: 0, to: test.count, by: max(1, test.count / 60)).map({ test[$0] }) {
                total += 1
                if model.classify(example.features).map({ Activity.key($0.label) }) == Activity.key(example.label) {
                    right += 1
                }
            }
        }
        return total > 0 ? Double(right) / Double(total) : nil
    }
}

/// Live recognition: classifies once a second and reports the majority of the last few.
public struct ActivityTracker: Sendable {
    private let classifier: ActivityClassifier
    private var window = WindowBuffer()
    private var recent: [ActivityClassifier.Guess?] = []

    public init(classifier: ActivityClassifier) {
        self.classifier = classifier
    }

    public mutating func reset() {
        window.reset()
        recent.removeAll()
    }

    /// The outer optional is nil when there is no news; the inner one when unsure.
    public mutating func add(_ sample: Sample) -> ActivityClassifier.Guess?? {
        guard let samples = window.add(sample) else { return nil }
        recent.append(classifier.classify(Activity.features(samples)))
        if recent.count > 5 { recent.removeFirst() }
        let known = recent.compactMap { $0 }
        guard let best = Dictionary(grouping: known, by: \.label).max(by: { $0.value.count < $1.value.count }),
              best.value.count * 2 > recent.count else { return .some(nil) }
        let confidence = best.value.reduce(0) { $0 + $1.confidence } / Double(recent.count)
        return .some(ActivityClassifier.Guess(label: best.key, confidence: confidence))
    }
}
