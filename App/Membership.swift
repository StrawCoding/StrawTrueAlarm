#if APPSTORE
import Foundation
import StoreKit

/// Lifetime membership: owning any one of the support purchases unlocks it.
@MainActor
final class Membership: ObservableObject {
    static let shared = Membership()
    static let productIDs = [30, 60, 150, 300].map { "xyz.wastebase.StrawTrueAlarm.lifetime.\($0)" }

    @Published private(set) var isMember = false
    @Published private(set) var products: [Product] = []
    @Published private(set) var isBusy = false
    @Published private(set) var message: String?
    @Published private(set) var isLoading = false
    private var updates: Task<Void, Never>?

    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update { await transaction.finish() }
                    await self?.refresh()
                }
            }
        }
        await refresh()
    }

    func refresh() async {
        var owned = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.revocationDate == nil,
               Self.productIDs.contains(transaction.productID) { owned = true }
        }
        isMember = owned
    }

    func loadProducts() async {
        guard products.isEmpty, !isLoading else { return }
        isLoading = true; message = nil
        defer { isLoading = false }
        products = ((try? await Product.products(for: Self.productIDs)) ?? []).sorted { $0.price < $1.price }
        if products.isEmpty { message = String(localized: "目前無法取得購買項目，請稍後再試。") }
    }

    func purchase(_ product: Product) async {
        guard !isBusy else { return }
        isBusy = true; message = nil
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                message = String(localized: "無法驗證這筆購買。")
            case .pending:
                message = String(localized: "購買等待核准中。")
            default:
                break
            }
        } catch { message = error.localizedDescription }
    }

    func restore() async {
        guard !isBusy else { return }
        isBusy = true; message = nil
        defer { isBusy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !isMember { message = String(localized: "找不到可回復的購買紀錄。") }
        } catch { message = error.localizedDescription }
    }
}
#endif
