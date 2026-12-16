import SwiftUI

@main
struct BeatMateApp: App {
    @StateObject private var store = StoreManager()
    @StateObject private var tuner = TunerEngine()
    @StateObject private var metronome = MetronomeEngine()
    @StateObject private var tonePlayer = TonePlayer()
    @StateObject private var languageSettings = LanguageSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(tuner)
                .environmentObject(metronome)
                .environmentObject(tonePlayer)
                .environmentObject(languageSettings)
        }
    }
}
