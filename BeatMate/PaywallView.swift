import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var languageSettings: LanguageSettings
    @Environment(\.dismiss) private var dismiss

    private var features: [(icon: String, text: String)] {
        let language = languageSettings.language
        return [
            ("guitars.fill", language.string(
                "Instrument presets with string-by-string targets (guitar, bass, ukulele, violin)")),
            ("metronome.fill", language.string(
                "Metronome subdivisions: eighths, triplets, sixteenths")),
            ("chart.xyaxis.line", language.string(
                "Pitch history graph for long-tone practice"))
        ]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("BeatMate Pro")
                            .font(.title2.bold())
                        Text("One-time purchase. No subscription, ever.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                Section("Everything in Pro") {
                    ForEach(features, id: \.text) { feature in
                        Label(feature.text, systemImage: feature.icon)
                    }
                }
                Section {
                    Button {
                        Task { await store.purchase() }
                    } label: {
                        HStack {
                            Text("Unlock Pro")
                            Spacer()
                            Text(store.product?.displayPrice ?? "$7.99")
                                .bold()
                        }
                    }
                    Button("Restore Purchase") {
                        Task { await store.restorePurchases() }
                    }
                    if let message = store.purchaseMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Text("The chromatic tuner, reference tones, basic metronome, and A4 calibration stay free forever. Pro unlocks the rest with one payment.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Pro")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onChange(of: store.isPro) { _, isPro in
                if isPro { dismiss() }
            }
        }
    }
}
