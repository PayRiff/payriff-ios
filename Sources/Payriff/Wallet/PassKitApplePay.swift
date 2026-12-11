import Foundation
#if canImport(PassKit)
import PassKit
#endif

/// Apple Pay through PassKit (CONTRACT §17.3, §17.6): whether the device can pay, and
/// `PKPaymentAuthorizationController` as the sheet. There is no Apple Pay on macOS, where the SDK
/// has no payment UI.
struct PassKitApplePay: ApplePayPlatform {
    func canMakePayments() -> Bool {
        canMakePayments(region: .az)
    }

    /// Whether the device can pay with the region's networks (CONTRACT §19.4): mada, Visa or
    /// Mastercard in region `ksa`, Visa or Mastercard otherwise.
    func canMakePayments(region: PayriffRegion) -> Bool {
        #if canImport(PassKit) && canImport(UIKit)
        return PKPaymentAuthorizationController.canMakePayments(
            usingNetworks: region.applePayNetworks,
            capabilities: ApplePayRequest.merchantCapabilities
        )
        #else
        return false
        #endif
    }

    @MainActor func makeSheet() -> any ApplePaySheet {
        #if canImport(PassKit) && canImport(UIKit)
        return PassKitApplePaySheet()
        #else
        return UnavailableApplePaySheet()
        #endif
    }
}

#if canImport(PassKit) && canImport(UIKit)
/// The Apple Pay sheet: `PKPaymentAuthorizationController`, which needs no view controller
/// (CONTRACT §17.6). Only the token's `paymentData` reaches the SDK; the payment's card details
/// and contact data stay here, and the SDK requests no contact fields.
@MainActor
final class PassKitApplePaySheet: NSObject, ApplePaySheet, PKPaymentAuthorizationControllerDelegate {
    private var controller: PKPaymentAuthorizationController?
    private weak var events: (any ApplePaySheetEvents)?
    private var presentCompletion: (@MainActor (Bool) -> Void)?
    private var dismissCompletions: [@MainActor () -> Void] = []

    func present(_ request: ApplePayRequest, events: any ApplePaySheetEvents, completion: @escaping @MainActor (Bool) -> Void) {
        let controller = PKPaymentAuthorizationController(paymentRequest: request.paymentRequest())
        controller.delegate = self
        self.controller = controller
        self.events = events
        presentCompletion = completion
        // PassKit may answer on any queue: the answer goes back to the main actor.
        controller.present { @Sendable [self] presented in
            Task { @MainActor in self.didPresent(presented) }
        }
    }

    private func didPresent(_ presented: Bool) {
        let completion = presentCompletion
        presentCompletion = nil
        if !presented { controller = nil }
        completion?(presented)
    }

    func dismiss(_ completion: @escaping @MainActor () -> Void) {
        guard let controller else {
            completion()
            return
        }
        dismissCompletions.append(completion)
        controller.dismiss { @Sendable [self] in
            Task { @MainActor in self.didDismiss() }
        }
    }

    private func didDismiss() {
        controller = nil
        let completions = dismissCompletions
        dismissCompletions.removeAll()
        for completion in completions { completion() }
    }

    // MARK: - PKPaymentAuthorizationControllerDelegate

    func paymentAuthorizationController(
        _ controller: PKPaymentAuthorizationController,
        didAuthorizePayment payment: PKPayment,
        handler completion: @escaping (PKPaymentAuthorizationResult) -> Void
    ) {
        let paymentData = payment.token.paymentData
        guard let events else {
            completion(PKPaymentAuthorizationResult(status: .failure, errors: nil))
            return
        }
        events.sheetDidAuthorize(paymentData: paymentData) { status in
            completion(PKPaymentAuthorizationResult(status: status == .success ? .success : .failure, errors: nil))
        }
    }

    func paymentAuthorizationControllerDidFinish(_ controller: PKPaymentAuthorizationController) {
        guard let events else {
            controller.dismiss(completion: nil)
            return
        }
        events.sheetDidFinish()
    }
}
#else
/// No Apple Pay sheet: it is never shown.
@MainActor
final class UnavailableApplePaySheet: ApplePaySheet {
    func present(_ request: ApplePayRequest, events: any ApplePaySheetEvents, completion: @escaping @MainActor (Bool) -> Void) {
        completion(false)
    }

    func dismiss(_ completion: @escaping @MainActor () -> Void) {
        completion()
    }
}
#endif
