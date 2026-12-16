import Foundation

struct PitchEstimate {
    let frequency: Double
    /// 0...1, derived from the YIN normalized difference at the
    /// chosen lag. 1 means a perfectly periodic signal.
    let confidence: Double
}

/// YIN pitch detection as a pure function on a sample buffer, kept
/// separate from AVAudioEngine so the algorithm can be reviewed and
/// tested without a device.
///
/// Why YIN: it is robust for monophonic instrument tones, needs no
/// FFT, and the lag search range naturally limits detection to
/// 30–2,000 Hz — high-frequency noise (a JP reviewer reported insect
/// sounds at 10–15 kHz hijacking the original app) can never become
/// a candidate.
enum PitchDetector {
    /// - Parameters:
    ///   - samples: mono Float samples, ideally 8,192 at 48 kHz.
    ///   - sampleRate: samples per second.
    /// - Returns: nil when the buffer is too quiet or not periodic
    ///   enough to trust.
    static func estimate(samples: [Float],
                         sampleRate: Double,
                         minFrequency: Double = 30,
                         maxFrequency: Double = 2000) -> PitchEstimate? {
        let count = samples.count
        guard count >= 1024, sampleRate > 0 else { return nil }

        // Silence / noise gate.
        var sumSquares: Float = 0
        for sample in samples { sumSquares += sample * sample }
        let rms = sqrt(sumSquares / Float(count))
        guard rms > 0.004 else { return nil }

        let maxLag = min(count / 2, Int(sampleRate / minFrequency))
        let minLag = max(2, Int(sampleRate / maxFrequency))
        guard maxLag > minLag + 2 else { return nil }

        // YIN step 1+2: difference function with cumulative mean
        // normalization. window is the integration length; using a
        // fixed window shorter than count - maxLag keeps every lag
        // comparable.
        let window = count - maxLag
        var difference = [Float](repeating: 0, count: maxLag + 1)
        for lag in 1...maxLag {
            var sum: Float = 0
            for i in 0..<window {
                let delta = samples[i] - samples[i + lag]
                sum += delta * delta
            }
            difference[lag] = sum
        }
        var normalized = [Float](repeating: 1, count: maxLag + 1)
        var runningSum: Float = 0
        for lag in 1...maxLag {
            runningSum += difference[lag]
            if runningSum > 0 {
                normalized[lag] = difference[lag] * Float(lag) / runningSum
            }
        }

        // Guard against above-range fundamentals aliasing into the
        // search range: a pure 12 kHz tone (the insect-noise
        // complaint) has an exact period multiple inside the range
        // and would otherwise read as a confident ~2,000 Hz. If a
        // deep minimum exists well below minLag, the true period is
        // shorter than we accept. Verified numerically: legitimate
        // tones up to 2,000 Hz keep this minimum above 0.25, while
        // 3 kHz+ tones drop it to ~0.
        if minLag > 5 {
            for lag in 2...(minLag - 3) where normalized[lag] < 0.05 {
                return nil
            }
        }

        // YIN step 3: first lag below threshold, then walk to the
        // local minimum. This prefers the true period over its
        // multiples (octave-down errors).
        let threshold: Float = 0.12
        var chosenLag: Int? = nil
        var lag = minLag
        while lag <= maxLag {
            if normalized[lag] < threshold {
                while lag + 1 <= maxLag && normalized[lag + 1] < normalized[lag] {
                    lag += 1
                }
                chosenLag = lag
                break
            }
            lag += 1
        }
        // No lag under threshold: accept the global minimum only if
        // it is still fairly periodic.
        if chosenLag == nil {
            var bestLag = minLag
            for candidate in minLag...maxLag where normalized[candidate] < normalized[bestLag] {
                bestLag = candidate
            }
            guard normalized[bestLag] < 0.25 else { return nil }
            chosenLag = bestLag
        }
        guard let period = chosenLag else { return nil }

        // YIN step 4: parabolic interpolation for sub-sample period.
        var refinedPeriod = Double(period)
        if period > 1 && period < maxLag {
            let alpha = Double(normalized[period - 1])
            let beta = Double(normalized[period])
            let gamma = Double(normalized[period + 1])
            let denominator = alpha - 2 * beta + gamma
            if denominator != 0 {
                refinedPeriod += 0.5 * (alpha - gamma) / denominator
            }
        }
        guard refinedPeriod > 0 else { return nil }

        let frequency = sampleRate / refinedPeriod
        guard frequency >= minFrequency && frequency <= maxFrequency else {
            return nil
        }
        let confidence = max(0.0, min(1.0, 1.0 - Double(normalized[period])))
        return PitchEstimate(frequency: frequency, confidence: confidence)
    }
}
