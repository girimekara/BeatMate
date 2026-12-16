import Foundation

/// Note / frequency math. All conversions take the A4 calibration
/// (415–466 Hz, default 440) so historical pitch and orchestra
/// tuning work without special cases.
enum NoteMath {
    static let names = ["C", "C♯", "D", "D♯", "E", "F",
                        "F♯", "G", "G♯", "A", "A♯", "B"]

    /// Frequency of a MIDI note number (69 = A4).
    static func frequency(midi: Double, a4: Double) -> Double {
        a4 * pow(2.0, (midi - 69.0) / 12.0)
    }

    /// Fractional MIDI note number of a frequency (69.0 = exactly A4).
    static func midiFloat(frequency: Double, a4: Double) -> Double {
        69.0 + 12.0 * log2(frequency / a4)
    }

    /// Display name like "A" or "F♯" for an integer MIDI note.
    static func name(midi: Int) -> String {
        let index = ((midi % 12) + 12) % 12
        return names[index]
    }

    /// Scientific pitch octave (60 = C4).
    static func octave(midi: Int) -> Int {
        midi / 12 - 1
    }

    static func fullName(midi: Int) -> String {
        "\(name(midi: midi))\(octave(midi: midi))"
    }
}

/// Transposing-instrument display. The tuner always measures concert
/// pitch; this only shifts the written note name shown, e.g. a B♭
/// clarinet playing written C sounds B♭, so the display adds 2
/// semitones to the measured pitch.
enum Transposition: Int, CaseIterable, Identifiable {
    case concert = 0
    case bFlat = 2
    case eFlat = 9
    case f = 7

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .concert: return "C"
        case .bFlat: return "B♭"
        case .eFlat: return "E♭"
        case .f: return "F"
        }
    }
}

/// Instrument tuning preset for string-by-string mode (Pro).
struct TuningPreset: Identifiable, Equatable {
    let id: String
    let nameEN: String
    let nameJA: String
    /// Open-string MIDI notes, low to high (ukulele: G C E A order).
    let strings: [Int]

    func name(language: AppLanguage) -> String {
        language == .japanese ? nameJA : nameEN
    }

    static let all: [TuningPreset] = [
        TuningPreset(id: "guitar", nameEN: "Guitar (standard)",
                     nameJA: "ギター（標準）",
                     strings: [40, 45, 50, 55, 59, 64]),
        TuningPreset(id: "guitarDropD", nameEN: "Guitar (drop D)",
                     nameJA: "ギター（ドロップD）",
                     strings: [38, 45, 50, 55, 59, 64]),
        TuningPreset(id: "bass", nameEN: "Bass guitar",
                     nameJA: "ベース",
                     strings: [28, 33, 38, 43]),
        TuningPreset(id: "ukulele", nameEN: "Ukulele",
                     nameJA: "ウクレレ",
                     strings: [67, 60, 64, 69]),
        TuningPreset(id: "violin", nameEN: "Violin",
                     nameJA: "ヴァイオリン",
                     strings: [55, 62, 69, 76])
    ]
}
