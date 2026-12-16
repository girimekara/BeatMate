import AVFoundation
import Foundation

/// Shared audio session setup.
///
/// `.measurement` mode disables system signal processing (AGC, noise
/// suppression) so pitch detection sees the raw microphone signal,
/// and reference tones / clicks are not colored. `.defaultToSpeaker`
/// keeps output on the loudspeaker while the mic is active — a
/// tuner that whispers into the earpiece is useless (a JP reviewer
/// reported the original's metronome becoming too quiet to use).
enum AudioSession {
    static func configure() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord,
                                    mode: .measurement,
                                    options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            // Non-fatal: engines surface their own start errors and
            // the UI explains the state. Never crash on audio setup.
        }
    }
}
