import Foundation

/// The state of ``PayriffPaymentView`` and the rules that turn it into what the view shows
/// (CONTRACT §16.14, §16.16, §17.9): the Pay button's text and whether it is enabled, the error
/// line under it, and the Apple Pay button. Free of UIKit, so `swift test` checks the rules on a
/// Mac.
struct PaymentViewState: Equatable {
    /// The order, as `retrieveOrder` described it when the view appeared.
    enum Order: Equatable {
        /// Not loaded yet.
        case loading
        /// The order can be paid by card.
        case payable(PayriffClientOrder)
        /// The order exists, but its status or payment methods do not allow a card payment.
        case notPayable(PayriffClientOrder)
        /// `retrieveOrder` failed.
        case failed(PayriffError)
    }

    var order = Order.loading
    /// Whether every field of the card form is valid.
    var isFormComplete = false
    /// Whether a payment runs.
    private(set) var isPaying = false
    /// A payment reached a status (success, declined, cancelled or pending): the view does not pay
    /// the order again.
    private(set) var isFinished = false
    /// Why the order can no longer be paid after a payment: a fatal error or `ORDER_NOT_PAYABLE`.
    private(set) var paymentError: PayriffError?
    /// The texts, in the view's language, with your texts (CONTRACT §18.6).
    var strings: CardStrings
    /// The style's word for the Pay button in place of `view.pay`; `nil` keeps `view.pay`.
    var payButtonLabel: String?
    /// The style's whole text of the Pay button (CONTRACT §18.1); `nil` keeps the word and the
    /// amount.
    var payButtonTitle: String?
    /// Whether a fatal error was reported through `onResult`; it is reported once.
    private(set) var reportedFatalError = false
    /// `DEVICE_COMPROMISED`, once the device integrity check refused card payments on this device
    /// (CONTRACT §16.16): Pay stays disabled, the order is not read, and the error line shows
    /// `view.deviceNotSupported`.
    private(set) var deviceRefusal: PayriffError?
    /// Whether `DEVICE_COMPROMISED` was reported through `onResult`; it is reported once.
    private(set) var reportedDeviceRefusal = false
    /// The Apple Pay sheet's request, once Apple Pay is offered for the loaded order (CONTRACT
    /// §17.3); `nil` while it is not, or not decided yet.
    var applePayRequest: ApplePayRequest?
    /// The device check's answer (CONTRACT §17.3 point 4, §20.3): whether this device can pay with
    /// Apple Pay, asked when the view appears, before the order is read, with a valid Apple Pay
    /// configuration; `nil` while it was not asked.
    var deviceCanPayWithApplePay: Bool?

    init(strings: CardStrings) {
        self.strings = strings
    }

    /// The order once loaded, payable or not.
    var loadedOrder: PayriffClientOrder? {
        switch order {
        case .payable(let order), .notPayable(let order): return order
        case .loading, .failed: return nil
        }
    }

    /// The Pay button's text (CONTRACT §18.1, `strings_override.json` → `payButton`): the style's
    /// ``payButtonTitle`` as it is; else `view.pay` (or the style's ``payButtonLabel``, or your
    /// ``PayriffStrings/pay``), then the amount and the currency once the order is loaded ("Pay
    /// 1.02 AZN"), the word alone while it loads.
    var payTitle: String {
        // A blank title or label counts as none (CONTRACT §16.14, §18.1).
        if let title = Self.nonBlank(payButtonTitle) { return title }
        let pay = Self.nonBlank(payButtonLabel) ?? strings.view(.pay)
        guard let order = loadedOrder, let amount = order.amount else { return pay }
        let currency = order.currency?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return [pay, Self.amountText(amount), currency].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Whether Pay can be tapped: the device may pay by card, the order is payable and was not
    /// paid from this view, every field is valid and no payment runs. Otherwise the button is
    /// shown at 50% opacity.
    var isPayEnabled: Bool {
        guard deviceRefusal == nil, case .payable = order, !isFinished, paymentError == nil else { return false }
        return isFormComplete && !isPaying
    }

    /// Whether Apple Pay is offered for the loaded order (CONTRACT §17.3) and the device was not
    /// refused.
    var isApplePayOffered: Bool {
        applePayRequest != nil && deviceRefusal == nil
    }

    /// Whether the Apple Pay button shows (CONTRACT §20.3): from the moment the device can pay,
    /// before the order arrives; then while Apple Pay is offered for the order. An order Apple Pay
    /// cannot pay, a failed read or a refused device hides it.
    var isApplePayShown: Bool {
        guard deviceRefusal == nil else { return false }
        if case .loading = order { return deviceCanPayWithApplePay == true }
        return isApplePayOffered
    }

    /// Whether the Apple Pay button can be tapped: Apple Pay is offered for the loaded order, the
    /// order was not paid from this view and can still be paid, and no payment runs (CONTRACT
    /// §17.9). The card form need not be complete, and the order need not accept cards. Otherwise,
    /// also while the order loads, the button is at 50% opacity.
    var isApplePayEnabled: Bool {
        isApplePayOffered && !isFinished && paymentError == nil && !isPaying
    }

    /// The error line under the button: `view.deviceNotSupported` on a compromised device, else
    /// why the order cannot be paid (`retrieveOrder`'s error message, `view.notPayable` in the
    /// view's language for an order that loaded but cannot be paid by card, or the error that
    /// ended a payment); `nil` while the order loads or can be paid (CONTRACT §16.14, §16.16).
    /// Your texts come first (CONTRACT §18.6): the device line and the not-payable line take your
    /// ``PayriffStrings/deviceNotSupported`` and ``PayriffStrings/notPayable``, else your
    /// ``PayriffStrings/errorMessages`` text for `DEVICE_COMPROMISED` and `ORDER_NOT_PAYABLE`; the
    /// line of any other error takes your ``PayriffStrings/errorMessages`` text for its code.
    var errorMessage: String? {
        if deviceRefusal != nil { return strings.errorLine(.deviceNotSupported, code: .deviceCompromised) }
        if let paymentError { return message(of: paymentError) }
        switch order {
        case .loading, .payable:
            return nil
        case .notPayable:
            return strings.errorLine(.notPayable, code: .orderNotPayable)
        case .failed(let error):
            return message(of: error)
        }
    }

    /// Whether the order should be loaded (again) when the view appears: it was never loaded, or
    /// loading failed with an error that is not fatal, such as `NETWORK_ERROR`. Never on a device
    /// that was refused.
    var needsOrder: Bool {
        guard deviceRefusal == nil else { return false }
        switch order {
        case .loading: return true
        case .failed(let error): return !error.isFatal
        case .payable, .notPayable: return false
        }
    }

    /// The order is about to be loaded: the button waits for it, the error line goes, and the
    /// Apple Pay decision and the device check's answer are forgotten; the view asks the device
    /// again before it reads the order.
    mutating func orderWillLoad() {
        order = .loading
        isFinished = false
        paymentError = nil
        applePayRequest = nil
        deviceCanPayWithApplePay = nil
    }

    /// The view now pays another order; a fatal error or a device refusal of the previous one does
    /// not count. The device is checked again before the new order is read.
    mutating func orderDidChange() {
        reportedFatalError = false
        deviceRefusal = nil
        reportedDeviceRefusal = false
        orderWillLoad()
    }

    /// The device integrity check refused card payments when the view appeared (CONTRACT §16.16).
    ///
    /// - Returns: The result to report through `onResult`: `failed(DEVICE_COMPROMISED)`, only the
    ///   first time.
    mutating func deviceWasRefused(_ error: PayriffError) -> PayriffResult? {
        deviceRefusal = error
        guard !reportedDeviceRefusal else { return nil }
        reportedDeviceRefusal = true
        return .failed(error)
    }

    /// Takes `retrieveOrder`'s answer.
    ///
    /// - Returns: The result to report through `onResult`: a fatal error (CONTRACT §16.9), only
    ///   the first time.
    mutating func orderDidLoad(_ result: Result<PayriffClientOrder, PayriffError>) -> PayriffResult? {
        switch result {
        case .success(let loaded):
            order = loaded.isPayableByCard ? .payable(loaded) : .notPayable(loaded)
            return nil
        case .failure(let error):
            order = .failed(error)
            guard error.isFatal, !reportedFatalError else { return nil }
            reportedFatalError = true
            return .failed(error)
        }
    }

    /// Pay or the Apple Pay button was tapped.
    mutating func paymentWillStart() {
        isPaying = true
    }

    /// The customer closed the Apple Pay sheet without paying: nothing is reported, and the view
    /// stays as it was (CONTRACT §17.8).
    mutating func paymentWasClosed() {
        isPaying = false
    }

    /// Takes the payment's result, by card or with Apple Pay, which the view then passes to
    /// `onResult`.
    ///
    /// A result with a status (success, declined, cancelled, pending) ends the view's payments. A
    /// fatal error or `ORDER_NOT_PAYABLE` means the order cannot be paid any more: its message
    /// goes under the button. `DEVICE_COMPROMISED` refuses the device as when the view appears,
    /// and hides the Apple Pay button. Any other failure (an invalid form, a payment Payriff
    /// refused, a network error, `WALLET_FAILED`) leaves Pay and the Apple Pay button as they were,
    /// so the customer can try again.
    mutating func paymentDidFinish(_ result: PayriffResult) {
        isPaying = false
        guard case .failed(let error) = result else {
            isFinished = true
            return
        }
        if error.code == .deviceCompromised {
            // Already reported through onResult with the payment's result.
            deviceRefusal = error
            reportedDeviceRefusal = true
            return
        }
        if error.isFatal || error.code == .orderNotPayable {
            paymentError = error
        }
        // Already reported through onResult with the payment's result.
        if error.isFatal { reportedFatalError = true }
    }

    /// An error's line: your ``PayriffStrings/errorMessages`` text for its code, else its message,
    /// else `view.notPayable` when it has none.
    private func message(of error: PayriffError) -> String {
        if let text = strings.overrides.errorMessage(for: error.code) { return text }
        let message = error.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? strings.view(.notPayable) : message
    }

    /// An amount as on Payriff's payment page: two decimals and `.` as the separator, without
    /// grouping (`1.02`, `10.50`, `1234.00`). Rounded half up to the cent, in decimal arithmetic;
    /// the wallets show the same text (``PaymentAmount``).
    static func amountText(_ amount: Decimal) -> String {
        PaymentAmount.text(amount)
    }

    /// `text` without surrounding white space, or `nil` when it is `nil` or blank (CONTRACT §16.14).
    static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
