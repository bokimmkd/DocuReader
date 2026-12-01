import Foundation
import StoreKit

@MainActor
final class LifetimeStore: ObservableObject {
    static let productID = "wreader_adfree_lifetime"
    @Published private(set) var product: Product?
    @Published private(set) var active = false
    @Published private(set) var busy = false
    @Published var message: String?
    private var listener: Task<Void, Never>?
    private var generation = 0

    func start() async {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self, case .verified(let tx) = result, tx.productID == Self.productID else { continue }
                self.apply(tx)
                await tx.finish()
            }
        }
        await refreshOwnership()
        await loadProduct()
    }

    func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first { $0.type == .nonConsumable }
            if product == nil { message = "Price unavailable. Please retry." }
        } catch { message = error.localizedDescription }
    }

    private func apply(_ tx: Transaction) {
        generation += 1
        active = tx.revocationDate == nil
    }

    private func refreshOwnership() async {
        let snapshot = generation
        let result = await Transaction.latest(for: Self.productID)
        guard snapshot == generation else { return }
        switch result {
        case .some(.verified(let tx)): apply(tx)
        case .none: active = false
        default: message = "Apple could not verify this purchase."
        }
    }

    func buy() async {
        guard !busy, !active, let product else { return }
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let tx)):
                guard tx.productID == Self.productID else { return }
                apply(tx)
                await tx.finish()
            case .success(.unverified): message = "Apple could not verify this purchase."
            case .pending: message = "Purchase awaiting approval."
            case .userCancelled: break
            @unknown default: message = "Please retry."
            }
        } catch { message = error.localizedDescription }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refreshOwnership()
            if !active && message == nil { message = "No active purchase was found." }
        } catch { message = error.localizedDescription }
    }
}
