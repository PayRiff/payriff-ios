import Foundation

/// The wallets of `POST /pay` (CONTRACT §17.7). Native iOS has Apple Pay only.
enum WalletMethod: String, Sendable {
    /// Apple Pay: `{"method":"APPLE_PAY", …}`.
    case applePay = "APPLE_PAY"

    /// The wallet's name in logs and messages.
    var displayName: String {
        switch self {
        case .applePay: return "Apple Pay"
        }
    }
}

/// A wallet's payment token for `POST /pay` (CONTRACT §17.7): sent as `encryptedMessage` exactly
/// as the wallet returned it, not re-encoded and not wrapped. It is never logged, and the textual
/// representations never show it.
struct WalletToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let method: WalletMethod
    /// The token as text.
    let text: String

    init(method: WalletMethod, text: String) {
        self.method = method
        self.text = text
    }

    /// Apple Pay's `PKPaymentToken.paymentData` read as UTF-8 text, unchanged (CONTRACT §17.6);
    /// `nil` when it is empty, blank or not UTF-8, as on the simulator.
    init?(applePayPaymentData data: Data) {
        guard let text = String(data: data, encoding: .utf8), ResponseParser.nonBlank(text) != nil else { return nil }
        self.init(method: .applePay, text: text)
    }

    var description: String { "WalletToken(\(method.rawValue), <redacted>)" }
    var debugDescription: String { description }
    /// No children, so `dump` never shows the token.
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// How the SDK completes the Apple Pay sheet after an authorization (CONTRACT §17.6).
enum ApplePaySheetStatus: String, Sendable {
    case success
    case failure
}

/// The Apple Pay sheet as the SDK drives it (CONTRACT §17.6): `PKPaymentAuthorizationController`
/// in the app (``PassKitApplePaySheet``), a fake in tests.
@MainActor
protocol ApplePaySheet: AnyObject {
    /// Presents the sheet for `request` and reports to `events`. `completion(false)` when it
    /// cannot be shown.
    func present(_ request: ApplePayRequest, events: any ApplePaySheetEvents, completion: @escaping @MainActor (Bool) -> Void)
    /// Dismisses the sheet; `completion` runs once it is gone.
    func dismiss(_ completion: @escaping @MainActor () -> Void)
}

/// What the Apple Pay sheet reports to the payment that presented it.
@MainActor
protocol ApplePaySheetEvents: AnyObject {
    /// The customer authorized the payment. `paymentData` is `PKPaymentToken.paymentData`; nothing
    /// else of the payment (no contact data) reaches the SDK. `completion` takes the sheet's status
    /// and must be called exactly once.
    func sheetDidAuthorize(paymentData: Data, completion: @escaping @MainActor (ApplePaySheetStatus) -> Void)
    /// The sheet finished: the customer closed it, or it is done after a status. The SDK
    /// dismisses it.
    func sheetDidFinish()
}

/// Apple Pay on the device (CONTRACT §17.3, §17.6): PassKit in the app (``PassKitApplePay``),
/// fakes in tests.
protocol ApplePayPlatform: Sendable {
    /// `PKPaymentAuthorizationController.canMakePayments(usingNetworks: [.visa, .masterCard],
    /// capabilities: .threeDSecure)`.
    func canMakePayments() -> Bool
    /// The same with the networks of `region` (CONTRACT §19.4): mada too in region `ksa`.
    func canMakePayments(region: PayriffRegion) -> Bool
    /// A new sheet for one payment.
    @MainActor func makeSheet() -> any ApplePaySheet
}

extension ApplePayPlatform {
    /// A platform without networks of its own per region: ``canMakePayments()``.
    func canMakePayments(region: PayriffRegion) -> Bool {
        canMakePayments()
    }
}

/// One Apple Pay payment (CONTRACT §17.6): the Apple Pay sheet, then the payment of its token with
/// the card flow's machinery (``CardPaymentFlow``: `POST /pay` over the pinned Client API,
/// `nextAction`, 3-D Secure and status polling). Free of UIKit and PassKit: the sheet is an
/// ``ApplePaySheet``.
///
/// After the authorization the sheet stays up while the token is paid, and the SDK completes it
/// exactly once (`wallet.json` → `applePaySheet`):
///
/// | Situation | Sheet | Then |
/// |---|---|---|
/// | final success status | `.success` | the result |
/// | final declined, cancelled or unexpected status | `.failure` | the result |
/// | `failed(…)` from `/pay` or the flow | `.failure` | the result |
/// | `nextAction` `challenge` or `redirect` | `.success` | the 3DS sheet once the sheet is gone |
/// | no final status 20 s after the authorization | `.success` | polling goes on; its result |
///
/// After `.failure` the SDK dismisses the sheet itself, so the customer cannot authorize again in
/// it. The outcome comes once the sheet is gone.
@MainActor
final class ApplePayPayment: ApplePaySheetEvents {
    /// How the payment ended.
    enum Outcome: Equatable, Sendable {
        /// The customer closed the sheet without authorizing: nothing was sent (CONTRACT §17.8).
        case closed
        /// The payment's result.
        case finished(PayriffResult)
    }

    /// How long the sheet may wait for a final status after the authorization.
    static let sheetBudget: TimeInterval = 20
    static let presentationFailedMessage = "Apple Pay could not be shown. Check the merchant identifier and the Apple Pay capability."
    static let missingTokenMessage = "Apple Pay returned no payment data."

    let orderId: String
    let request: ApplePayRequest
    private let sheet: any ApplePaySheet
    private let clock: any PaymentClock
    /// Marks the sheet as up from presenting until it is gone (CONTRACT §16.0 item 4).
    private let presence: ApplePaySheetPresence
    private var holdsPresence = false
    /// Makes the flow that pays an authorized token.
    private let makeFlow: @MainActor (WalletToken) -> CardPaymentFlow

    private var outcomeContinuation: CheckedContinuation<Outcome, Never>?
    private var hasAuthorized = false
    /// The authorization's completion until the sheet's status is known.
    private var authorizationCompletion: (@MainActor (ApplePaySheetStatus) -> Void)?
    private var isDismissRequested = false
    private var isSheetDismissed = false
    private var dismissalWaiters: [CheckedContinuation<Void, Never>] = []
    private var budgetTask: Task<Void, Never>?
    /// The flow paying the token, once authorized (tests).
    private(set) var flow: CardPaymentFlow?
    /// The statuses the sheet was completed with (tests): one per authorization.
    private(set) var sheetStatuses: [ApplePaySheetStatus] = []

    init(
        orderId: String,
        request: ApplePayRequest,
        sheet: any ApplePaySheet,
        clock: any PaymentClock,
        presence: ApplePaySheetPresence = .shared,
        makeFlow: @escaping @MainActor (WalletToken) -> CardPaymentFlow
    ) {
        self.orderId = orderId
        self.request = request
        self.sheet = sheet
        self.clock = clock
        self.presence = presence
        self.makeFlow = makeFlow
    }

    /// Presents the sheet and runs the payment to its outcome, which comes once the sheet is gone.
    func run() async -> Outcome {
        await withCheckedContinuation { continuation in
            outcomeContinuation = continuation
            Log.info("Apple Pay for order \(orderId): presenting the sheet.")
            presence.begin()
            holdsPresence = true
            sheet.present(request, events: self) { [weak self] presented in
                self?.sheetWasPresented(presented)
            }
        }
    }

    private func sheetWasPresented(_ presented: Bool) {
        if !presented { releasePresence() }
        guard !presented, !hasAuthorized else { return }
        Log.error("The Apple Pay sheet could not be presented; check the merchant identifier and the Apple Pay capability.")
        finish(.finished(.failed(.walletFailed(Self.presentationFailedMessage))))
    }

    private func finish(_ outcome: Outcome) {
        budgetTask?.cancel()
        budgetTask = nil
        guard let continuation = outcomeContinuation else { return }
        outcomeContinuation = nil
        continuation.resume(returning: outcome)
    }

    // MARK: - Sheet events

    func sheetDidAuthorize(paymentData: Data, completion: @escaping @MainActor (ApplePaySheetStatus) -> Void) {
        // One authorization per sheet: another one is refused and never sent.
        guard !hasAuthorized, outcomeContinuation != nil else {
            completion(.failure)
            return
        }
        hasAuthorized = true
        authorizationCompletion = completion
        Log.info("Apple Pay authorized for order \(orderId).")
        startBudget()
        Task { @MainActor in await self.pay(paymentData) }
    }

    func sheetDidFinish() {
        dismissSheet()
        guard !hasAuthorized, outcomeContinuation != nil else { return }
        // CONTRACT §17.8: closed without paying.
        Log.info("Apple Pay sheet: closed")
        Task { @MainActor in
            await self.sheetDismissal()
            self.finish(.closed)
        }
    }

    // MARK: - Payment

    private func pay(_ paymentData: Data) async {
        let result: PayriffResult
        if let token = WalletToken(applePayPaymentData: paymentData) {
            let flow = makeFlow(token)
            // CONTRACT §17.6: challenge and redirect open the 3DS sheet once this sheet is gone.
            flow.willPresentThreeDSSheet = { [weak self] in await self?.yieldSheetToThreeDS() }
            self.flow = flow
            result = await flow.run()
        } else {
            Log.error("Apple Pay returned no payment data; nothing was sent.")
            result = .failed(.walletFailed(Self.missingTokenMessage))
        }
        budgetTask?.cancel()
        complete(Self.sheetStatus(for: result))
        await sheetDismissal()
        finish(.finished(result))
    }

    /// The sheet's status for a result (`wallet.json` → `applePaySheet`): `.success` for a final
    /// success and while no status is final; `.failure` for a final declined, cancelled or
    /// unexpected status and for every failure.
    static func sheetStatus(for result: PayriffResult) -> ApplePaySheetStatus {
        switch result {
        case .success:
            return .success
        case .declined, .cancelled, .failed:
            return .failure
        case .pending(_, let reason):
            return reason == .unexpectedStatus ? .failure : .success
        }
    }

    /// The 3DS sheet follows: this sheet completes with `.success` and goes away first.
    private func yieldSheetToThreeDS() async {
        Log.info("3-D Secure follows; the Apple Pay sheet closes first.")
        complete(.success)
        await sheetDismissal()
    }

    private func startBudget() {
        let clock = clock
        budgetTask = Task { @MainActor [weak self] in
            do {
                try await clock.sleep(for: Self.sheetBudget)
            } catch {
                return
            }
            self?.budgetExpired()
        }
    }

    private func budgetExpired() {
        guard authorizationCompletion != nil else { return }
        Log.info("No final status \(Int(Self.sheetBudget)) s after the Apple Pay authorization; the sheet closes and the status is checked further.")
        complete(.success)
    }

    /// Completes the sheet, once per authorization. After `.failure` the SDK dismisses it, so the
    /// customer cannot authorize again in the same sheet.
    private func complete(_ status: ApplePaySheetStatus) {
        guard let completion = authorizationCompletion else { return }
        authorizationCompletion = nil
        sheetStatuses.append(status)
        Log.info("Apple Pay sheet: \(status.rawValue)")
        completion(status)
        if status == .failure { dismissSheet() }
    }

    // MARK: - Dismissal

    private func dismissSheet() {
        guard !isDismissRequested else { return }
        isDismissRequested = true
        sheet.dismiss { [weak self] in self?.sheetWasDismissed() }
    }

    private func releasePresence() {
        guard holdsPresence else { return }
        holdsPresence = false
        presence.end()
    }

    private func sheetWasDismissed() {
        releasePresence()
        isSheetDismissed = true
        let waiters = dismissalWaiters
        dismissalWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    /// Returns once the sheet is gone.
    private func sheetDismissal() async {
        guard !isSheetDismissed else { return }
        await withCheckedContinuation { dismissalWaiters.append($0) }
    }

    /// Whether the sheet is gone (tests).
    var isSheetGone: Bool { isSheetDismissed }
}

extension Payriff {
    /// The running Apple Pay payment; non-`nil` from the tap until its outcome.
    static var activeApplePayPayment: ApplePayPayment?
}
