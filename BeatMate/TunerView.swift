import SwiftUI
import UIKit

struct TunerView: View {
    @EnvironmentObject private var tuner: TunerEngine
    @EnvironmentObject private var tonePlayer: TonePlayer
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var languageSettings: LanguageSettings

    @AppStorage("beatmate.a4") private var a4: Double = 440
    @AppStorage("beatmate.transposition") private var transpositionRaw: Int = 0
    @AppStorage("beatmate.preset") private var presetID: String = "guitar"
    @State private var showingPaywall = false

    private var transposition: Transposition {
        Transposition(rawValue: transpositionRaw) ?? .concert
    }

    private var preset: TuningPreset {
        TuningPreset.all.first { $0.id == presetID } ?? TuningPreset.all[0]
    }

    private var measuredMidiFloat: Double? {
        guard let frequency = tuner.frequency else { return nil }
        return NoteMath.midiFloat(frequency: frequency, a4: a4)
    }

    private var nearestMidi: Int? {
        measuredMidiFloat.map { Int($0.rounded()) }
    }

    private var inTune: Bool {
        tuner.frequency != nil && abs(tuner.cents) <= 5
    }

    var body: some View {
        NavigationStack {
            Group {
                if tuner.permission == .denied {
                    permissionDeniedView
                } else {
                    tunerContent
                }
            }
            .navigationTitle("Tuner")
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
        }
        .onAppear {
            tuner.a4 = a4
            tuner.start()
        }
        .onDisappear {
            tuner.stop()
            tonePlayer.stop()
        }
        .onChange(of: a4) { _, newValue in
            tuner.a4 = newValue
        }
        .onChange(of: tonePlayer.isPlaying) { _, playing in
            // Do not let the tuner hear its own reference tone.
            tuner.isPaused = playing
        }
    }

    // MARK: - Main content

    private var tunerContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                noteDisplay
                gauge
                readoutRow
                referenceToneButton
                Divider()
                settingsSection
                Divider()
                presetSection
                Divider()
                historySection
            }
            .padding()
        }
    }

    private var noteDisplay: some View {
        VStack(spacing: 2) {
            if let nearestMidi {
                Text(NoteMath.name(midi: nearestMidi + transposition.rawValue))
                    .font(.system(size: 84, weight: .bold, design: .rounded))
                    .foregroundStyle(inTune ? Color.green : Color.primary)
                Text("\(NoteMath.octave(midi: nearestMidi + transposition.rawValue))")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else {
                Text("—")
                    .font(.system(size: 84, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("Play a note")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 130)
    }

    /// Cent needle gauge, ±50 cents. Ticks every 10 cents, center
    /// tick highlighted; green within ±5 cents.
    private var gauge: some View {
        ZStack {
            ForEach(-5...5, id: \.self) { tick in
                Rectangle()
                    .fill(tick == 0 ? Color.green : Color.secondary)
                    .frame(width: tick == 0 ? 3 : 2,
                           height: tick == 0 ? 26 : 16)
                    .offset(y: -86)
                    .rotationEffect(.degrees(Double(tick) * 10))
            }
            Rectangle()
                .fill(inTune ? Color.green : Color.accentColor)
                .frame(width: 4, height: 92)
                .offset(y: -46)
                .rotationEffect(.degrees(clampedCents))
                .animation(.easeOut(duration: 0.08), value: tuner.cents)
            Circle()
                .fill(Color.primary)
                .frame(width: 14, height: 14)
            Text("♭")
                .font(.title2)
                .offset(x: -118, y: -30)
                .foregroundStyle(.secondary)
            Text("♯")
                .font(.title2)
                .offset(x: 118, y: -30)
                .foregroundStyle(.secondary)
        }
        .frame(height: 120)
    }

    private var clampedCents: Double {
        max(-50, min(50, tuner.cents))
    }

    private var readoutRow: some View {
        HStack(spacing: 24) {
            VStack {
                Text(centsText)
                    .font(.title3.monospacedDigit().bold())
                Text("cents")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack {
                Text(frequencyText)
                    .font(.title3.monospacedDigit().bold())
                Text("Hz")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack {
                Text(directionText)
                    .font(.title3.bold())
                    .foregroundStyle(inTune ? Color.green : Color.primary)
                Text(" ")
                    .font(.caption)
            }
        }
    }

    private var centsText: String {
        guard tuner.frequency != nil else { return "—" }
        return String(format: "%+.0f", tuner.cents)
    }

    private var frequencyText: String {
        guard let frequency = tuner.frequency else { return "—" }
        return String(format: "%.1f", frequency)
    }

    /// Sound-back guidance: which way to move. (JP reviewers asked
    /// for KORG-style sound-back; the reference tone button plus
    /// this direction readout covers it.)
    private var directionText: String {
        let language = languageSettings.language
        guard tuner.frequency != nil else { return "—" }
        if inTune {
            return language.string("In tune")
        }
        return tuner.cents < 0
            ? language.string("Flat — raise")
            : language.string("Sharp — lower")
    }

    private var referenceToneButton: some View {
        Button {
            if let nearestMidi {
                tonePlayer.toggle(midi: nearestMidi, a4: a4)
            }
        } label: {
            Label(tonePlayer.isPlaying
                      ? languageSettings.language.string("Stop tone")
                      : languageSettings.language.string("Hear reference tone"),
                  systemImage: tonePlayer.isPlaying
                      ? "stop.circle.fill" : "speaker.wave.2.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .disabled(nearestMidi == nil && !tonePlayer.isPlaying)
    }

    // MARK: - Settings

    private var settingsSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("A4 calibration")
                Spacer()
                Stepper(value: $a4, in: 415...466, step: 1) {
                    Text("\(Int(a4)) Hz")
                        .monospacedDigit()
                }
                .fixedSize()
            }
            HStack {
                Text("Transposition")
                Spacer()
                Picker("Transposition", selection: $transpositionRaw) {
                    ForEach(Transposition.allCases) { item in
                        Text(item.label).tag(item.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
        }
    }

    // MARK: - Presets (Pro)

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Instrument preset")
                    .font(.headline)
                Spacer()
                if !UnlockLimits.canUsePresets(isPro: store.isPro) {
                    proBadge
                }
            }
            if UnlockLimits.canUsePresets(isPro: store.isPro) {
                Picker("Instrument preset", selection: $presetID) {
                    ForEach(TuningPreset.all) { item in
                        Text(item.name(language: languageSettings.language))
                            .tag(item.id)
                    }
                }
                .pickerStyle(.menu)
                stringChips
            } else {
                Button {
                    showingPaywall = true
                } label: {
                    Label("String-by-string targets for guitar, bass, ukulele, and violin",
                          systemImage: "lock.fill")
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stringChips: some View {
        HStack(spacing: 8) {
            ForEach(Array(preset.strings.enumerated()), id: \.offset) { _, midi in
                let centsToString = cents(toMidi: midi)
                let isNearest = nearestStringMidi == midi
                let stringInTune = centsToString.map { abs($0) <= 5 } ?? false
                VStack(spacing: 2) {
                    Text(NoteMath.fullName(midi: midi))
                        .font(.headline.monospacedDigit())
                    Image(systemName: stringInTune
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(stringInTune
                                         ? Color.green : Color.secondary)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isNearest
                              ? Color.accentColor.opacity(0.18)
                              : Color.secondary.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isNearest ? Color.accentColor : Color.clear,
                                lineWidth: 2)
                )
            }
        }
    }

    private var nearestStringMidi: Int? {
        guard let measuredMidiFloat else { return nil }
        return preset.strings.min {
            abs(Double($0) - measuredMidiFloat)
                < abs(Double($1) - measuredMidiFloat)
        }
    }

    private func cents(toMidi midi: Int) -> Double? {
        guard let measuredMidiFloat else { return nil }
        return (measuredMidiFloat - Double(midi)) * 100
    }

    // MARK: - Pitch history (Pro)

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pitch history")
                    .font(.headline)
                Spacer()
                if !UnlockLimits.canUseHistoryGraph(isPro: store.isPro) {
                    proBadge
                }
            }
            if UnlockLimits.canUseHistoryGraph(isPro: store.isPro) {
                historyGraph
                    .frame(height: 110)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.secondary.opacity(0.08))
                    )
            } else {
                Button {
                    showingPaywall = true
                } label: {
                    Label("See pitch drift over time for long-tone practice",
                          systemImage: "lock.fill")
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var historyGraph: some View {
        Canvas { context, size in
            let midY = size.height / 2
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: 0, y: midY))
            zeroLine.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(zeroLine,
                           with: .color(.green.opacity(0.6)),
                           lineWidth: 1)
            let points = tuner.history
            guard points.count > 1,
                  let first = points.first,
                  let last = points.last else { return }
            let span = max(1, last.date.timeIntervalSince(first.date))
            var path = Path()
            for (index, point) in points.enumerated() {
                let x = size.width
                    * point.date.timeIntervalSince(first.date) / span
                let clamped = max(-50, min(50, point.cents))
                let y = midY - (clamped / 50) * (size.height / 2 - 6)
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 2)
        }
    }

    private var proBadge: some View {
        Text("Pro")
            .font(.caption.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor))
            .foregroundStyle(Color.white)
    }

    // MARK: - Permission

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            ContentUnavailableView {
                Label("Microphone is off", systemImage: "mic.slash.fill")
            } description: {
                Text("The tuner needs the microphone to detect pitch. Audio is processed on this device only and is never recorded or uploaded. The metronome and reference tones work without it.")
            }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
