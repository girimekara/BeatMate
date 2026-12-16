import Foundation
import StoreKit

/// Free / Pro limits defined by the product spec (2026-12-16).
/// The practice core — chromatic tuner, reference tones, basic
/// metronome, A4 calibration — stays free so it can be trusted
/// before paying. Pro adds instrument presets, subdivisions, and
/// the pitch history graph.
enum UnlockLimits {
    static func canUsePresets(isPro: Bool) -> Bool { isPro }
    static func canUseSubdivisions(isPro: Bool) -> Bool { isPro }
    static func canUseHistoryGraph(isPro: Bool) -> Bool { isPro }
}

/// StoreKit 2 manager for the one-time (non-consumable) Pro unlock,
/// $7.99 — the same price as the original app, no subscription.
/// The product must be registered in App Store Connect (and in
/// BeatMate.storekit for local testing) before purchase works.
/// Mirrors the AnatomyMate StoreManager pattern.
@MainActor
final class StoreManager: ObservableObject {
    static let proProductID = "com.beatmate.pro.unlock"

    @Published private(set) var isPro = false
    @Published private(set) var product: Product?
    @Published var purchaseMessage: String?

    private var updatesTask: Task<Void, Never>? = nil

    init() {
        updatesTask = listenForTransactions()
        Task { await loadProduct() }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.proProductID])
            product = products.first
        } catch {
            // Load failures stay silent; the paywall should not show
            // a raw error before any purchase attempt.
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.proProductID {
                owned = true
            }
        }
        isPro = owned
    }

    func purchase() async {
        purchaseMessage = nil
        guard let product else {
            purchaseMessage = AppLanguage.stored.string(
                "The Pro product is not available yet.")
            return
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    isPro = true
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            purchaseMessage = error.localizedDescription
        }
    }

    func restorePurchases() async {
        do {
            try await AppStore.sync()
        } catch {
            purchaseMessage = error.localizedDescription
        }
        await refreshEntitlements()
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task(priority: .background) {
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
    }
}
