import AVFoundation
import Foundation

/// Reference-tone generator. Tones are pre-rendered buffers played
/// immediately — a JP reviewer left the original app over tone
/// latency ("the sound swells in after pressing the key"), so there
/// is no envelope swell and no synthesis delay here.
@MainActor
final class TonePlayer: ObservableObject {
    @Published private(set) var playingMidi: Int?

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var fadeTask: Task<Void, Never>?
    private var playingA4: Double = 440
    private var observers: [NSObjectProtocol] = []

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

    /// Recover from interruptions and route / configuration
    /// changes instead of leaving a silent "playing" state.
    private func installObservers() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] note in
                guard let self,
                      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw),
                      type == .began
                else { return }
                self.stop()
            })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: .main) { [weak self] _ in
                guard let self, let midi = self.playingMidi else { return }
                self.play(midi: midi, a4: self.playingA4)
            })
    }

    var isPlaying: Bool { playingMidi != nil }

    func toggle(midi: Int, a4: Double) {
        if playingMidi == midi {
            stop()
        } else {
            play(midi: midi, a4: a4)
        }
    }

    func play(midi: Int, a4: Double) {
        fadeTask?.cancel()
        AudioSession.configure()
        if !engine.isRunning {
            engine.prepare()
            do {
                try engine.start()
            } catch {
                return
            }
        }
        let frequency = NoteMath.frequency(midi: Double(midi), a4: a4)
        let sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0,
              let buffer = Self.renderTone(frequency: frequency,
                                           sampleRate: sampleRate) else {
            return
        }
        player.stop()
        player.volume = 0
        playingMidi = midi
        playingA4 = a4
        // Integer-cycle buffer + .loops = seamless sustain with no
        // periodic dip. The stop fade prevents clicks.
        player.scheduleBuffer(buffer, at: nil, options: [.loops],
                              completionHandler: nil)
        player.play()
        fadeTask = Task { [weak self] in
            guard let self else { return }
            for step in stride(from: 0.2, through: 1.0, by: 0.2) {
                if Task.isCancelled { return }
                self.player.volume = Float(step)
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
    }

    func stop() {
        guard playingMidi != nil else { return }
        playingMidi = nil
        // Short volume ramp so stopping does not click.
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            guard let self else { return }
            for step in stride(from: 0.8, through: 0.0, by: -0.2) {
                if Task.isCancelled { return }
                self.player.volume = Float(step)
                try? await Task.sleep(nanoseconds: 15_000_000)
            }
            self.player.stop()
            self.player.volume = 1
        }
    }

    /// Sine buffer holding an integer number of cycles so it loops
    /// seamlessly. A quiet second harmonic keeps low notes audible
    /// on phone speakers while the fundamental stays dominant for
    /// tuning by ear.
    private static func renderTone(frequency: Double,
                                   sampleRate: Double) -> AVAudioPCMBuffer? {
        let cycles = max(1, Int((sampleRate * 2.0 / frequency).rounded()))
        let frames = Int((Double(cycles) * sampleRate / frequency).rounded())
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate,
                                         channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            // Phase from cycle position keeps the loop point exact.
            let phase = 2 * Double.pi * Double(cycles) * Double(i)
                / Double(frames)
            let value = sin(phase) * 0.55 + sin(phase * 2) * 0.10
            channel[i] = Float(value)
        }
        return buffer
    }
}
