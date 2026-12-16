import SwiftUI

struct MetronomeView: View {
    @EnvironmentObject private var metronome: MetronomeEngine
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var languageSettings: LanguageSettings

    @AppStorage("beatmate.bpm") private var bpm: Double = 100
    @AppStorage("beatmate.beatsPerBar") private var beatsPerBar: Int = 4
    @AppStorage("beatmate.subdivision") private var subdivision: Int = 1
    @AppStorage("beatmate.metronomeVolume") private var volume: Double = 0.9

    @State private var isEditingBPM = false
    @State private var tapDates: [Date] = []
    @State private var showingPaywall = false

    private let signatures: [(beats: Int, label: String)] = [
        (2, "2/4"), (3, "3/4"), (4, "4/4"), (5, "5/4"), (6, "6/8")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    beatDots
                    bpmDisplay
                    bpmControls
                    tapTempoButton
                    Divider()
                    signaturePicker
                    subdivisionPicker
                    volumeControl
                    startStopButton
                }
                .padding()
            }
            .navigationTitle("Metronome")
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
        }
        .onAppear { syncEngine(restart: false) }
        .onDisappear { metronome.stop() }
    }

    // MARK: - Beat indicator

    /// Dots driven by the same sample timeline as the clicks, so
    /// the picture cannot drift from the sound.
    private var beatDots: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
            let current = metronome.currentBeat()
            HStack(spacing: 14) {
                ForEach(0..<max(1, beatsPerBar), id: \.self) { beat in
                    let isActive = current?.beatInBar == beat
                    Circle()
                        .fill(isActive
                              ? (beat == 0 ? Color.green : Color.accentColor)
                              : Color.secondary.opacity(0.25))
                        .frame(width: isActive ? 30 : 22,
                               height: isActive ? 30 : 22)
                        .animation(.easeOut(duration: 0.08), value: isActive)
                }
            }
            .frame(height: 36)
        }
    }

    // MARK: - BPM

    private var bpmDisplay: some View {
        VStack(spacing: 0) {
            Text("\(Int(bpm.rounded()))")
                .font(.system(size: 76, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("BPM")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private var bpmControls: some View {
        HStack(spacing: 16) {
            Button {
                setBPM(bpm - 1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title)
            }
            Slider(value: $bpm, in: 30...300, step: 1) { editing in
                isEditingBPM = editing
                if !editing {
                    syncEngine(restart: true)
                }
            }
            Button {
                setBPM(bpm + 1)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title)
            }
        }
    }

    private var tapTempoButton: some View {
        Button {
            registerTap()
        } label: {
            Label("Tap tempo", systemImage: "hand.tap.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
    }

    private func setBPM(_ value: Double) {
        bpm = max(30, min(300, value))
        syncEngine(restart: true)
    }

    private func registerTap() {
        let now = Date()
        if let last = tapDates.last, now.timeIntervalSince(last) > 2 {
            tapDates.removeAll()
        }
        tapDates.append(now)
        if tapDates.count > 6 {
            tapDates.removeFirst()
        }
        guard tapDates.count >= 2,
              let first = tapDates.first,
              let last = tapDates.last else { return }
        let interval = last.timeIntervalSince(first)
            / Double(tapDates.count - 1)
        guard interval > 0 else { return }
        setBPM((60 / interval).rounded())
    }

    // MARK: - Pickers

    private var signaturePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time signature")
                .font(.headline)
            Picker("Time signature", selection: $beatsPerBar) {
                ForEach(signatures, id: \.beats) { signature in
                    Text(signature.label).tag(signature.beats)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: beatsPerBar) { _, _ in
                syncEngine(restart: true)
            }
        }
    }

    private var subdivisionPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Subdivision")
                    .font(.headline)
                Spacer()
                if !UnlockLimits.canUseSubdivisions(isPro: store.isPro) {
                    Text("Pro")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(Color.white)
                }
            }
            Picker("Subdivision", selection: $subdivision) {
                Text("Quarter").tag(1)
                Text("Eighths").tag(2)
                Text("Triplets").tag(3)
                Text("Sixteenths").tag(4)
            }
            .pickerStyle(.segmented)
            .onChange(of: subdivision) { _, newValue in
                if newValue != 1
                    && !UnlockLimits.canUseSubdivisions(isPro: store.isPro) {
                    subdivision = 1
                    showingPaywall = true
                } else {
                    syncEngine(restart: true)
                }
            }
        }
    }

    private var volumeControl: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
                .foregroundStyle(.secondary)
            Slider(value: $volume, in: 0...1)
                .onChange(of: volume) { _, newValue in
                    metronome.volume = Float(newValue)
                }
            Image(systemName: "speaker.wave.3.fill")
                .foregroundStyle(.secondary)
        }
    }

    private var startStopButton: some View {
        Button {
            if metronome.isPlaying {
                metronome.stop()
            } else {
                syncEngine(restart: false)
                metronome.start()
            }
        } label: {
            Label(metronome.isPlaying
                      ? languageSettings.language.string("Stop")
                      : languageSettings.language.string("Start"),
                  systemImage: metronome.isPlaying
                      ? "stop.fill" : "play.fill")
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
    }

    private func syncEngine(restart: Bool) {
        metronome.bpm = bpm
        metronome.beatsPerBar = beatsPerBar
        metronome.subdivision = UnlockLimits.canUseSubdivisions(isPro: store.isPro)
            ? subdivision : 1
        metronome.volume = Float(volume)
        if restart {
            metronome.restartIfPlaying()
        }
    }
}
