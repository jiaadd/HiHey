import Foundation
import StoreKit

/// One StoreKit 1 consumer for every native purchase and queue redelivery.
/// Apple owns unfinished transaction persistence; content is never cached here.
@MainActor
final class PurchaseCoordinator: NSObject, SKPaymentTransactionObserver, SKProductsRequestDelegate, SKRequestDelegate {
    enum PurchaseOutcome { case confirmed, cancelled, pending }
    static let shared = PurchaseCoordinator()

    private struct ProductLookup {
        let request: SKProductsRequest
        let completion: CheckedContinuation<[SKProduct], Error>
        let timeout: Task<Void, Never>
    }
    private struct Submission {
        let accountID: UUID
        let completion: CheckedContinuation<PurchaseOutcome, Never>
        let timeout: Task<Void, Never>
    }
    private let queue = SKPaymentQueue.default()
    private var started = false
    private var observer: NSObjectProtocol?
    private var lookups: [ObjectIdentifier: ProductLookup] = [:]
    private var submissions: [String: Submission] = [:]
    private var activeProducts = Set<String>()
    private var processing = Set<String>()
    private var finished = Set<String>()
    private var finishedFailures = Set<ObjectIdentifier>()
    private var receiptRequest: SKReceiptRefreshRequest?
    private var receiptWaiters: [CheckedContinuation<Void, Error>] = []
    private var receiptTimeout: Task<Void, Never>?
    private(set) var lastError: String?

    private override init() { super.init() }

    /// Install at app launch, before login/network work. This never starts a
    /// payment and never finishes an uncredited purchased transaction.
    func start() {
        guard !started else { return }
        started = true
        queue.add(self)
        observer = NotificationCenter.default.addObserver(forName: .sessionChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in await self.recover() }
        }
        Task { await recover() }
    }

    func products(for identifiers: [String]) async throws -> [SKProduct] {
        start()
        let requested = Set(identifiers.filter { !$0.isEmpty })
        guard !requested.isEmpty else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            let request = SKProductsRequest(productIdentifiers: requested)
            let key = ObjectIdentifier(request)
            let timeout = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let lookup = self?.lookups.removeValue(forKey: key) else { return }
                lookup.request.cancel()
                lookup.completion.resume(throwing: APIError(code: "products_unavailable", message: "The App Store did not return the packages. Please try again."))
            }
            lookups[key] = ProductLookup(request: request, completion: continuation, timeout: timeout)
            request.delegate = self
            request.start()
        }
    }

    func purchase(_ product: SKProduct) async throws -> PurchaseOutcome {
        start()
        guard SKPaymentQueue.canMakePayments() else { throw APIError(code: "payments_not_allowed", message: "Purchases are not allowed on this device.") }
        guard !activeProducts.contains(product.productIdentifier) else { throw APIError(code: "purchase_pending", message: "The App Store is still processing this package. Please wait for its result.") }
        let wallet = try await APIClient.shared.call("wallet.get")
        guard wallet.flag("iap_ready") else { throw APIError.configuration }
        guard let accountID = UUID(uuidString: wallet.text("app_account_token")),
              SessionStore.shared.user?.text("id").lowercased() == accountID.uuidString.lowercased() else {
            throw APIError(code: "purchase_account_mismatch", message: "Sign in again before purchasing.")
        }
        try Task.checkCancellation()
        // A second entry can resume while wallet.get is awaiting the server.
        // Check again before creating a payment or replacing its continuation.
        guard !activeProducts.contains(product.productIdentifier) else { throw APIError(code: "purchase_pending", message: "The App Store is still processing this package. Please wait for its result.") }
        // Account changes cannot retarget an already submitted Apple payment.
        let payment = SKMutablePayment(product: product)
        payment.quantity = 1
        payment.applicationUsername = accountID.uuidString.lowercased()
        activeProducts.insert(product.productIdentifier)
        lastError = nil
        return await withCheckedContinuation { continuation in
            let timeout = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                self?.lastError = "The App Store is still processing your purchase. Any successful payment will be confirmed for its original account."
                self?.completeSubmission(product.productIdentifier, outcome: .pending)
            }
            submissions[product.productIdentifier] = Submission(accountID: accountID, completion: continuation, timeout: timeout)
            queue.add(payment)
        }
    }

    /// Replay only genuinely unfinished queue items. Consumables already
    /// finished by the App Store are not restorable purchases or new credits.
    func recover(allowReceiptRefresh: Bool = false) async {
        start()
        guard SessionStore.shared.isSignedIn else { return }
        for transaction in queue.transactions {
            switch transaction.transactionState {
            case .purchased:
                activeProducts.insert(transaction.payment.productIdentifier)
                await confirm(transaction, mayRefreshReceipt: allowReceiptRefresh)
            case .failed: handleFailure(transaction)
            case .purchasing, .deferred: activeProducts.insert(transaction.payment.productIdentifier)
            case .restored:
                lastError = "This transaction is not a new consumable purchase. Consumable diamonds cannot be restored as a new purchase."
            @unknown default: break
            }
        }
    }

    func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        for transaction in transactions {
            let productID = transaction.payment.productIdentifier
            switch transaction.transactionState {
            case .purchasing: activeProducts.insert(productID)
            case .deferred:
                activeProducts.insert(productID)
                lastError = "Your purchase is awaiting App Store approval. No diamonds have been added yet."
                completeSubmission(productID, outcome: .pending)
            case .failed: handleFailure(transaction)
            case .purchased:
                activeProducts.insert(productID)
                let initiatedHere = submissions[productID] != nil
                Task { await confirm(transaction, mayRefreshReceipt: initiatedHere) }
            case .restored:
                // Only the explicitly configured consumable catalog is used.
                // An unexpected restorable product must not become a recharge.
                lastError = "This transaction is not a new consumable purchase. Consumable diamonds cannot be restored as a new purchase."
                completeSubmission(productID, outcome: .pending)
            @unknown default:
                lastError = "The App Store has not confirmed this purchase yet."
                completeSubmission(productID, outcome: .pending)
            }
        }
    }

    func paymentQueue(_ queue: SKPaymentQueue, removedTransactions transactions: [SKPaymentTransaction]) {
        // Failure objects have no stable transaction ID. Release their identity
        // once StoreKit removes them so a future object can reuse that address.
        for transaction in transactions { finishedFailures.remove(ObjectIdentifier(transaction)) }
    }

    private func handleFailure(_ transaction: SKPaymentTransaction) {
        let key = ObjectIdentifier(transaction)
        guard !finishedFailures.contains(key) else { return }
        finishedFailures.insert(key)
        let productID = transaction.payment.productIdentifier
        activeProducts.remove(productID)
        let cancelled = (transaction.error as? SKError)?.code == .paymentCancelled
        if !cancelled { lastError = "The App Store could not complete your payment. No diamonds were added." }
        queue.finishTransaction(transaction)
        completeSubmission(productID, outcome: cancelled ? .cancelled : .pending)
    }

    private func confirm(_ transaction: SKPaymentTransaction, mayRefreshReceipt: Bool) async {
        let productID = transaction.payment.productIdentifier
        guard let transactionID = transaction.transactionIdentifier, !transactionID.isEmpty else {
            lastError = "The transaction identifier is not available yet. Your payment remains pending confirmation."
            completeSubmission(productID, outcome: .pending)
            return
        }
        if finished.contains(transactionID) {
            // Apple can redeliver an already credited transaction if its
            // previous finish did not complete. Retry only queue removal;
            // never verify or credit the same transaction a second time here.
            queue.finishTransaction(transaction)
            let anotherPaymentIsPending = submissions[productID] != nil || queue.transactions.contains { candidate in
                guard candidate.payment.productIdentifier == productID else { return false }
                if let id = candidate.transactionIdentifier, finished.contains(id) { return false }
                switch candidate.transactionState {
                case .purchasing, .deferred, .purchased: return true
                case .failed, .restored: return false
                @unknown default: return true
                }
            }
            if !anotherPaymentIsPending { activeProducts.remove(productID) }
            return
        }
        // A concurrent observer/manual recovery may already be confirming this
        // unfinished transaction; it must retain its pending payment lock.
        guard !processing.contains(transactionID) else { return }
        guard let ownerText = transaction.payment.applicationUsername, let ownerID = UUID(uuidString: ownerText) else {
            lastError = "This purchase has no verified app account association. It remains unconfirmed."
            completeSubmission(productID, outcome: .pending)
            return
        }
        guard SessionStore.shared.isSignedIn,
              SessionStore.shared.user?.text("id").lowercased() == ownerID.uuidString.lowercased() else {
            lastError = "Sign in to the account that made this purchase to finish confirming it."
            completeSubmission(productID, outcome: .pending)
            return
        }
        // Prevent an old/new same-SKU callback from completing another account's UI.
        if let submission = submissions[productID], submission.accountID != ownerID {
            lastError = "An earlier purchase is awaiting confirmation for its original account."
            return
        }
        processing.insert(transactionID)
        defer { processing.remove(transactionID) }
        do {
            let epoch = SessionStore.shared.generation
            let receipt = try await appReceipt(mayRefresh: mayRefreshReceipt)
            guard epoch == SessionStore.shared.generation,
                  SessionStore.shared.user?.text("id").lowercased() == ownerID.uuidString.lowercased() else { throw CancellationError() }
            // product_id is an expected value only. Edge must read every actual
            // transaction fact, including the account token, from trusted PAY verification.
            let confirmation = try await APIClient.shared.call("wallet.confirm", [
                "transaction_id": transactionID, "receipt": receipt,
                "product_id": productID, "request_id": "apple-\(transactionID)"
            ])
            guard confirmation.text("status") == "confirmed", confirmation.flag("credited"),
                  confirmation.text("transaction_id") == transactionID else {
                throw APIError(code: "purchase_confirming", message: "Payment is awaiting server confirmation. Retry this purchase's confirmation without paying again.")
            }
            // The authoritative, idempotent Supabase ledger committed before
            // removing this item from Apple's durable unfinished queue.
            finished.insert(transactionID)
            activeProducts.remove(productID)
            queue.finishTransaction(transaction)
            lastError = nil
            completeSubmission(productID, outcome: .confirmed)
            NotificationCenter.default.post(name: .contentChanged, object: nil)
        } catch {
            lastError = error is CancellationError
                ? "Sign in to the original account to confirm this purchase."
                : "Payment has not been credited yet. \(error.localizedDescription) Use Retry pending purchases; do not pay again for this transaction."
            completeSubmission(productID, outcome: .pending)
            // Deliberately leave purchased transactions unfinished on any
            // uncertain verification/ownership/network/ledger outcome.
        }
    }

    private func completeSubmission(_ productID: String, outcome: PurchaseOutcome) {
        guard let submission = submissions.removeValue(forKey: productID) else { return }
        submission.timeout.cancel()
        submission.completion.resume(returning: outcome)
    }

    private func appReceipt(mayRefresh: Bool) async throws -> String {
        if let data = readReceipt() { return data.base64EncodedString() }
        guard mayRefresh else { throw APIError(code: "receipt_missing", message: "Open the wallet and retry confirmation to request an App Store receipt.") }
        try await refreshReceipt()
        guard let data = readReceipt() else { throw APIError(code: "receipt_missing", message: "The App Store receipt is not available yet.") }
        return data.base64EncodedString()
    }
    private func readReceipt() -> Data? {
        guard let url = Bundle.main.appStoreReceiptURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize, size > 0, size <= 524_288,
              let data = try? Data(contentsOf: url), data.count == size else { return nil }
        return data
    }
    /// A receipt refresh may display Apple's authentication prompt. It is
    /// bounded and used only after a real purchase callback/manual retry.
    private func refreshReceipt() async throws {
        try await withCheckedThrowingContinuation { continuation in
            receiptWaiters.append(continuation)
            guard receiptRequest == nil else { return }
            let request = SKReceiptRefreshRequest()
            receiptRequest = request
            request.delegate = self
            receiptTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled else { return }
                self?.receiptRequest?.cancel()
                self?.completeReceiptRefresh(APIError(code: "receipt_unavailable", message: "The App Store receipt request timed out. Please retry confirmation later."))
            }
            request.start()
        }
    }
    private func completeReceiptRefresh(_ error: Error?) {
        receiptTimeout?.cancel(); receiptTimeout = nil
        receiptRequest?.delegate = nil; receiptRequest = nil
        let waiting = receiptWaiters; receiptWaiters.removeAll()
        for continuation in waiting {
            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        }
    }
    func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        guard let lookup = lookups.removeValue(forKey: ObjectIdentifier(request)) else { return }
        lookup.timeout.cancel()
        #if DEBUG
        NSLog("HiHey StoreKit catalog: bundle=%@ valid=%@ invalid=%@", Bundle.main.bundleIdentifier ?? "", response.products.map(\.productIdentifier).sorted().joined(separator: ","), response.invalidProductIdentifiers.sorted().joined(separator: ","))
        #endif
        lookup.completion.resume(returning: response.products)
    }
    func requestDidFinish(_ request: SKRequest) {
        if request === receiptRequest { completeReceiptRefresh(nil) }
    }
    func request(_ request: SKRequest, didFailWithError error: Error) {
        if request === receiptRequest { completeReceiptRefresh(APIError(code: "receipt_unavailable", message: "The App Store receipt could not be refreshed. Please retry confirmation.")); return }
        if let lookup = lookups.removeValue(forKey: ObjectIdentifier(request)) {
            lookup.timeout.cancel()
            #if DEBUG
            let failure = error as NSError
            NSLog("HiHey StoreKit catalog failed: domain=%@ code=%ld", failure.domain, failure.code)
            #endif
            lookup.completion.resume(throwing: APIError(code: "products_unavailable", message: "The App Store packages could not be loaded. Please try again."))
        }
    }
}
