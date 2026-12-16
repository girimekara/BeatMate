import AVFoundation
import Foundation

/// Metronome with sample-accurate scheduling.
///
/// Clicks are pre-rendered buffers scheduled ahead on the audio
/// timeline with `AVAudioTime(sampleTime:)` — the click times are
/// exact to the sample and cannot drift. A refill timer only tops
/// up the schedule; it never determines when a click sounds. (A
/// Timer-driven metronome, by contrast, inherits runloop jitter —
/// the "metronome latency" complaint against the original app.)
@MainActor
final class MetronomeEngine: ObservableObject {
    @Published private(set) var isPlaying = false

    var bpm: Double = 100
    var beatsPerBar: Int = 4
    /// Clicks per beat: 1 = quarter, 2 = eighths, 3 = triplets,
    /// 4 = sixteenths (Pro feature, gated in the view).
    var subdivision: Int = 1
    var volume: Float = 0.9 {
        didSet { player.volume = volume }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var sampleRate: Double = 48_000
    private var accentBuffer: AVAudioPCMBuffer?
    private var beatBuffer: AVAudioPCMBuffer?
    private var subdivisionBuffer: AVAudioPCMBuffer?

    /// Timeline state. `nextEventTime` is in samples on the player
    /// node's timeline, kept as Double so fractional samples per
    /// beat do not accumulate rounding drift.
    private var anchorSampleTime: Double = 0
    private var nextEventTime: Double = 0
    private var nextBeatInBar = 0
    private var nextSubdivision = 0
    private var refillTimer: Timer?

    private var observers: [NSObjectProtocol] = []
    private var resumeAfterInterruption = false

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: nil)
        installObservers()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Recover from interruptions (calls, Siri) and route /
    /// configuration changes instead of going silently dead with
    /// isPlaying still set. (Same defensive pattern as TunerEngine.)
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
                    if self.isPlaying {
                        self.resumeAfterInterruption = true
                        self.stop()
                    }
                } else if type == .ended && self.resumeAfterInterruption {
                    self.resumeAfterInterruption = false
                    self.start()
                }
            })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main) { [weak self] _ in
                guard let self, self.isPlaying, !self.engine.isRunning
                else { return }
                self.start()
            })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: .main) { [weak self] _ in
                guard let self, self.isPlaying else { return }
                self.start()
            })
    }

    func start() {
        AudioSession.configure()
        if !engine.isRunning {
            engine.prepare()
            do {
                try engine.start()
            } catch {
                return
            }
        }
        sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0 else { return }
        renderClicksIfNeeded()
        player.stop()
        player.volume = volume

        // Anchor slightly in the future so the first click is not
        // scheduled in the past.
        let now = currentSampleTime()
        anchorSampleTime = now + sampleRate * 0.15
        nextEventTime = anchorSampleTime
        nextBeatInBar = 0
        nextSubdivision = 0
        player.play()
        scheduleAhead()
        isPlaying = true

        refillTimer?.invalidate()
        refillTimer = Timer.scheduledTimer(withTimeInterval: 0.1,
                                           repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scheduleAhead() }
        }
    }

    func stop() {
        refillTimer?.invalidate()
        refillTimer = nil
        player.stop()
        isPlaying = false
    }

    /// Parameter changes while playing restart the schedule from the
    /// next moment. A brief reset beats a drifting or doubled click.
    func restartIfPlaying() {
        if isPlaying {
            start()
        }
    }

    /// Current beat for the visual indicator, derived from the same
    /// sample timeline the clicks were scheduled on, so picture and
    /// sound stay in sync. Returns nil when stopped.
    func currentBeat() -> (beatInBar: Int, phase: Double)? {
        guard isPlaying else { return nil }
        let samplesPerBeat = sampleRate * 60.0 / bpm
        guard samplesPerBeat > 0 else { return nil }
        let elapsed = currentSampleTime() - anchorSampleTime
        if elapsed < 0 {
            return (0, 0)
        }
        let beatFloat = elapsed / samplesPerBeat
        let beat = Int(beatFloat) % max(1, beatsPerBar)
        return (beat, beatFloat - floor(beatFloat))
    }

    // MARK: - Scheduling

    private func currentSampleTime() -> Double {
        if let nodeTime = player.lastRenderTime,
           let playerTime = player.playerTime(forNodeTime: nodeTime) {
            return Double(playerTime.sampleTime)
        }
        return 0
    }

    private func scheduleAhead() {
        guard bpm >= 1 else { return }
        guard isPlaying || nextEventTime == anchorSampleTime else { return }
        // Defensive: if the timeline fell far behind (engine was
        // stopped by the system), re-anchor instead of scheduling a
        // burst of past clicks.
        if nextEventTime < currentSampleTime() - sampleRate {
            anchorSampleTime = currentSampleTime() + sampleRate * 0.15
            nextEventTime = anchorSampleTime
            nextBeatInBar = 0
            nextSubdivision = 0
        }
        let horizon = currentSampleTime() + sampleRate * 2.0
        let samplesPerSubdivision = sampleRate * 60.0 / bpm / Double(max(1, subdivision))
        while nextEventTime < horizon {
            let buffer: AVAudioPCMBuffer?
            if nextSubdivision == 0 {
                buffer = nextBeatInBar == 0 ? accentBuffer : beatBuffer
            } else {
                buffer = subdivisionBuffer
            }
            if let buffer {
                let when = AVAudioTime(sampleTime: AVAudioFramePosition(nextEventTime),
                                       atRate: sampleRate)
                player.scheduleBuffer(buffer, at: when, options: [],
                                      completionHandler: nil)
            }
            nextEventTime += samplesPerSubdivision
            nextSubdivision += 1
            if nextSubdivision >= max(1, subdivision) {
                nextSubdivision = 0
                nextBeatInBar = (nextBeatInBar + 1) % max(1, beatsPerBar)
            }
        }
    }

    // MARK: - Click rendering

    private func renderClicksIfNeeded() {
        // Re-render if the sample rate changed (route change).
        if let existing = accentBuffer,
           existing.format.sampleRate == sampleRate {
            return
        }
        accentBuffer = Self.renderClick(frequency: 2000, amplitude: 0.95,
                                        sampleRate: sampleRate)
        beatBuffer = Self.renderClick(frequency: 1500, amplitude: 0.8,
                                      sampleRate: sampleRate)
        subdivisionBuffer = Self.renderClick(frequency: 1000, amplitude: 0.5,
                                             sampleRate: sampleRate)
    }

    /// Short decaying sine burst. Full-scale-ish amplitude: a JP
    /// reviewer reported the original's metronome becoming too
    /// quiet to use at maximum volume.
    private static func renderClick(frequency: Double,
                                    amplitude: Double,
                                    sampleRate: Double) -> AVAudioPCMBuffer? {
        let frames = Int(sampleRate * 0.05)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate,
                                         channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            let t = Double(i) / sampleRate
            let envelope = exp(-t * 90)
            channel[i] = Float(sin(2 * Double.pi * frequency * t)
                               * amplitude * envelope)
        }
        return buffer
    }
}
