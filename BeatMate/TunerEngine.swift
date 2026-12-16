import AVFoundation
import Foundation

/// Thread-safe sample accumulator + YIN analysis on a background
/// queue. The audio tap only appends samples; analysis copies the
/// newest 8,192 and runs off the audio thread.
final class PitchAnalyzer {
    var onEstimate: ((PitchEstimate?) -> Void)?

    private let queue = DispatchQueue(label: "beatmate.pitch",
                                      qos: .userInitiated)
    private var buffer: [Float] = []
    private var sampleRate: Double = 48_000
    private var lastAnalysis = Date.distantPast
    private let windowSize = 8192

    func setSampleRate(_ rate: Double) {
        queue.async { self.sampleRate = rate }
    }

    func append(_ samples: [Float]) {
        queue.async {
            self.buffer.append(contentsOf: samples)
            if self.buffer.count > self.windowSize * 2 {
                self.buffer.removeFirst(self.buffer.count - self.windowSize * 2)
            }
            let now = Date()
            guard self.buffer.count >= self.windowSize,
                  now.timeIntervalSince(self.lastAnalysis) > 0.04 else {
                return
            }
            self.lastAnalysis = now
            let window = Array(self.buffer.suffix(self.windowSize))
            let estimate = PitchDetector.estimate(samples: window,
                                                  sampleRate: self.sampleRate)
            let callback = self.onEstimate
            DispatchQueue.main.async { callback?(estimate) }
        }
    }

    func reset() {
        queue.async {
            self.buffer.removeAll()
            self.lastAnalysis = .distantPast
        }
    }
}

/// Microphone pitch tracking for the tuner.
///
/// Reliability is the point: the original app's newest JP review
/// reports its sound breaking after switching apps. This engine
/// rebuilds its graph on interruptions, route changes, and engine
/// configuration changes instead of limping on in a broken state.
@MainActor
final class TunerEngine: ObservableObject {
    enum Permission {
        case undetermined
        case granted
        case denied
    }

    struct HistoryPoint: Identifiable {
        let id = UUID()
        let date: Date
        let cents: Double
    }

    @Published private(set) var permission: Permission = .undetermined
    @Published private(set) var isListening = false
    @Published private(set) var frequency: Double?
    @Published private(set) var cents: Double = 0
    @Published private(set) var history: [HistoryPoint] = []

    /// A4 calibration in Hz, set from the view (persisted there).
    var a4: Double = 440
    /// While a reference tone plays, ignore the mic so the tuner
    /// does not detect its own speaker.
    var isPaused = false

    private let engine = AVAudioEngine()
    private let analyzer = PitchAnalyzer()
    private var wantListening = false
    private var recentFrequencies: [Double] = []
    private var lastEstimateDate = Date.distantPast
    private var lastNearestMidi: Int?
    private var observers: [NSObjectProtocol] = []

    init() {
        permission = Self.currentPermission()
        analyzer.onEstimate = { [weak self] estimate in
            self?.handle(estimate)
        }
        installObservers()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    static func currentPermission() -> Permission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        case .undetermined: return .undetermined
        @unknown default: return .undetermined
        }
    }

    func start() {
        wantListening = true
        isPaused = false
        // R2: permission may have changed in Settings while away.
        permission = Self.currentPermission()
        switch permission {
        case .granted:
            startEngine()
        case .undetermined:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.permission = granted ? .granted : .denied
                    if granted && self.wantListening {
                        self.startEngine()
                    }
                }
            }
        case .denied:
            break
        }
    }

    func stop() {
        wantListening = false
        stopEngine()
    }

    // MARK: - Engine lifecycle

    private func startEngine() {
        guard !engine.isRunning else {
            isListening = true
            return
        }
        AudioSession.configure()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        analyzer.setSampleRate(format.sampleRate)
        analyzer.reset()
        input.removeTap(onBus: 0)
        let analyzer = self.analyzer
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { return }
            let samples = Array(UnsafeBufferPointer(start: channel,
                                                    count: frames))
            analyzer.append(samples)
        }
        engine.prepare()
        do {
            try engine.start()
            isListening = true
        } catch {
            isListening = false
        }
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning {
            engine.stop()
        }
        isListening = false
        frequency = nil
        recentFrequencies.removeAll()
        lastNearestMidi = nil
    }

    /// Rebuild the graph after interruptions / route changes /
    /// configuration changes — the fix for the original app's
    /// "sound breaks after switching apps" complaint.
    private func restartIfNeeded() {
        guard wantListening, permission == .granted else { return }
        stopEngine()
        startEngine()
    }

    private func installObservers() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                if type == .began {
                    self.stopEngine()
                } else if type == .ended {
                    self.restartIfNeeded()
                }
            })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.restartIfNeeded()
            })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: .main) { [weak self] _ in
                self?.restartIfNeeded()
            })
    }

    // MARK: - Estimate handling (main actor)

    private func handle(_ estimate: PitchEstimate?) {
        guard isListening, !isPaused else { return }
        guard let estimate, estimate.confidence > 0.55 else {
            if Date().timeIntervalSince(lastEstimateDate) > 0.8 {
                frequency = nil
                recentFrequencies.removeAll()
                lastNearestMidi = nil
            }
            return
        }
        lastEstimateDate = Date()
        recentFrequencies.append(estimate.frequency)
        if recentFrequencies.count > 3 {
            recentFrequencies.removeFirst()
        }
        let sorted = recentFrequencies.sorted()
        let median = sorted[sorted.count / 2]
        frequency = median

        let midiFloat = NoteMath.midiFloat(frequency: median, a4: a4)
        let nearest = Int(midiFloat.rounded())
        let rawCents = (midiFloat - Double(nearest)) * 100
        if lastNearestMidi == nearest {
            cents = cents * 0.6 + rawCents * 0.4
        } else {
            cents = rawCents
            lastNearestMidi = nearest
        }

        history.append(HistoryPoint(date: Date(), cents: rawCents))
        let cutoff = Date().addingTimeInterval(-12)
        history.removeAll { $0.date < cutoff }
        if history.count > 300 {
            history.removeFirst(history.count - 300)
        }
    }
}
