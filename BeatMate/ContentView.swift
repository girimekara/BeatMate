import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var languageSettings: LanguageSettings
    // Kept outside the language-identity rebuild below so switching
    // language stays on the current tab.
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            TunerView()
                .tabItem {
                    Label("Tuner", systemImage: "tuningfork")
                }
                .tag(0)
            MetronomeView()
                .tabItem {
                    Label("Metronome", systemImage: "metronome.fill")
                }
                .tag(1)
            ToneView()
                .tabItem {
                    Label("Tone", systemImage: "music.note")
                }
                .tag(2)
            HelpView()
                .tabItem {
                    Label("Help", systemImage: "info.circle")
                }
                .tag(3)
        }
        // In-app language selection: the environment locale drives
        // all view-literal strings, and a fresh identity makes tab
        // labels and navigation titles re-resolve immediately,
        // without an app restart. (AnatomyMate pattern.)
        .environment(\.locale, languageSettings.language.locale)
        .id(languageSettings.language)
    }
}
