import SwiftUI

/// Reference-tone generator: tap a note to hear it, tap again to
/// stop. Follows the same A4 calibration as the tuner.
struct ToneView: View {
    @EnvironmentObject private var tonePlayer: TonePlayer
    @AppStorage("beatmate.a4") private var a4: Double = 440
    @State private var octave: Int = 4

    private let columns = [
        GridItem(.flexible()), GridItem(.flexible()),
        GridItem(.flexible()), GridItem(.flexible())
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        Text("Octave")
                            .font(.headline)
                        Spacer()
                        Stepper(value: $octave, in: 2...6) {
                            Text("\(octave)")
                                .monospacedDigit()
                                .font(.headline)
                        }
                        .fixedSize()
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(0..<12, id: \.self) { semitone in
                            noteButton(semitone: semitone)
                        }
                    }
                    Text("Tones follow the A4 calibration set in the Tuner tab (\(Int(a4)) Hz). Tap a playing note again to stop it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .navigationTitle("Tone")
        }
        .onDisappear {
            tonePlayer.stop()
        }
        .onChange(of: octave) { _, _ in
            tonePlayer.stop()
        }
    }

    private func noteButton(semitone: Int) -> some View {
        let midi = (octave + 1) * 12 + semitone
        let isPlaying = tonePlayer.playingMidi == midi
        let isSharp = NoteMath.name(midi: midi).contains("♯")
        return Button {
            tonePlayer.toggle(midi: midi, a4: a4)
        } label: {
            VStack(spacing: 2) {
                Text(NoteMath.name(midi: midi))
                    .font(.title3.bold())
                Image(systemName: isPlaying
                      ? "stop.fill" : "play.fill")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isPlaying
                          ? Color.accentColor
                          : (isSharp
                             ? Color.secondary.opacity(0.22)
                             : Color.secondary.opacity(0.10)))
            )
            .foregroundStyle(isPlaying ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}
