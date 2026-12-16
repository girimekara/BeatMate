import SwiftUI

struct HelpView: View {
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var languageSettings: LanguageSettings
    @State private var showingPaywall = false

    var body: some View {
        NavigationStack {
            List {
                Section("Language") {
                    Picker("Language", selection: $languageSettings.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("How to tune") {
                    Text("Play one note at a time, close to the phone. The needle shows how far you are from the nearest note in cents (100 cents = one semitone). Green within 5 cents means in tune.")
                    Text("Use A4 calibration to match your ensemble (440 Hz is standard; many orchestras use 442 Hz). Transposition changes only the written note name shown, for B♭, E♭, and F instruments.")
                    Text("Hear reference tone plays the nearest note so you can tune by ear. The tuner pauses while it plays so it does not hear itself.")
                }
                Section("Metronome") {
                    Text("Clicks are scheduled on the audio timeline sample by sample, so the tempo does not drift or jitter. The first beat of each bar is accented and shown in green.")
                    Text("Tap tempo: tap the button in time with the music and the BPM follows your taps.")
                }
                Section("Microphone and privacy") {
                    Text("The microphone is used only to detect pitch, on this device. Nothing is recorded, stored, or uploaded. The metronome and reference tones work without microphone permission.")
                }
                Section("About accuracy") {
                    Text("Pitch detection works best with a single sustained note in a quiet room. Very low notes, heavy vibrato, and noisy rooms can make the reading jump; the displayed frequency is the median of recent readings to steady it.")
                }
                Section("Pro") {
                    if store.isPro {
                        Label("Pro is unlocked. Thank you!",
                              systemImage: "checkmark.seal.fill")
                    } else {
                        Button {
                            showingPaywall = true
                        } label: {
                            Label("Unlock instrument presets, subdivisions, and pitch history",
                                  systemImage: "lock.open.fill")
                        }
                        Button("Restore Purchase") {
                            Task { await store.restorePurchases() }
                        }
                    }
                }
            }
            .navigationTitle("Help")
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
        }
    }
}
