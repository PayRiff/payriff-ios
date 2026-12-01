#if canImport(UIKit) && canImport(WebKit)
import UIKit

@available(iOSApplicationExtension, unavailable)
@MainActor
extension Payriff {
    /// Whether Apple Pay is offered for `order` (CONTRACT §17.3), with the current configuration,
    /// on a device that passed the integrity check.
    ///
    /// - Parameter deviceAnswer: The device check's answer when it was asked before, as the
    ///   payment view does when it appears (``applePayDeviceCheck()``); `nil` asks PassKit now.
    static func applePayOffer(for order: PayriffClientOrder, deviceAnswer: Bool? = nil) -> ApplePayOffer {
        let config = configuration
        let region = config?.region ?? .az
        return ApplePayOffer.decide(
            config: config?.applePay,
            region: region,
            isDeviceTrusted: true,
            order: order,
            canMakePayments: { deviceAnswer ?? services.applePay.canMakePayments(region: region) },
            appName: { services.appName() }
        )
    }

    /// The payment view's device check (CONTRACT §17.3 point 4, §20.3), asked when the view appears,
    /// right after the device integrity check and before the order is read: whether this device
    /// can pay with Apple Pay with the region's networks (CONTRACT §19.4). PassKit answers at once.
    /// `nil` without a valid Apple Pay configuration (point 1): the device is not asked.
    static func applePayDeviceCheck() -> Bool? {
        let config = configuration
        guard ApplePayOffer.unmetPrecondition(config: config?.applePay, isDeviceTrusted: true) == nil else { return nil }
        return services.applePay.canMakePayments(region: config?.region ?? .az)
    }

    /// Starts an Apple Pay payment from a tap (CONTRACT §17.6): one payment at a time, the device
    /// integrity check, the configuration and the order's credentials, then the Apple Pay sheet
    /// with `request`. The token is paid like a card (``CardPaymentFlow``), and 3-D Secure opens in
    /// the SDK's sheet from `anchor`'s window, or from `presenter`, in `language` with `strings`.
    ///
    /// `attestation` is what the order read by the payment view or the button asks for (CONTRACT
    /// §21.2): the token's `/pay` carries it.
    ///
    /// `completion` runs exactly once on the main actor, after the sheet is gone. Early failures
    /// are delivered asynchronously, so `completion` never runs inside this call.
    @discardableResult
    static func startApplePayPayment(
        _ request: ApplePayRequest,
        orderId: String,
        clientSecret: String,
        attestation: OrderAttestation?,
        anchor: UIView?,
        presenter: UIViewController?,
        language: PayriffLanguage,
        strings: PayriffStrings,
        opener: (any ExternalURLOpening)? = nil,
        completion: @escaping @MainActor (ApplePayPayment.Outcome) -> Void
    ) -> ApplePayPayment? {
        func fail(_ error: PayriffError) -> ApplePayPayment? {
            Log.error("The Apple Pay payment could not start: \(error.code.rawValue): \(error.message)")
            Task { @MainActor in completion(.finished(.failed(error))) }
            return nil
        }

        // One payment at a time, by card or with Apple Pay (CONTRACT §9.5).
        guard !isPaymentInProgress else { return fail(.paymentInProgress) }
        // CONTRACT §17.11: the device is checked on the tap, and again right before POST /pay,
        // with the configuration the payment started with.
        let allowsCompromisedDevices = configuration?.allowCompromisedDevices ?? false
        if let refusal = deviceIntegrityError(allowCompromisedDevices: allowsCompromisedDevices) {
            return fail(refusal)
        }
        let context: CardContext
        switch cardContext(orderId: orderId, clientSecret: clientSecret) {
        case .failure(let error): return fail(error)
        case .success(let value): context = value
        }
        let ui = CardFlowPresenter(anchor: anchor, presenter: presenter, language: language, strings: strings, opener: opener ?? ApplicationURLOpener())
        let clock = services.clock
        let appAttestor = services.appAttestor
        let payment = ApplePayPayment(
            orderId: context.orderId,
            request: request,
            sheet: services.applePay.makeSheet(),
            clock: clock,
            makeFlow: { token in
                CardPaymentFlow(
                    orderId: context.orderId,
                    wallet: token,
                    attestation: attestation,
                    apiHost: context.apiHost,
                    dependencies: CardPaymentFlow.Dependencies(
                        client: context.client,
                        clock: clock,
                        checkDevice: { deviceIntegrityError(allowCompromisedDevices: allowsCompromisedDevices) },
                        appAttestor: appAttestor
                    ),
                    ui: ui
                )
            }
        )
        activeApplePayPayment = payment
        Task { @MainActor in
            let outcome = await payment.run()
            activeApplePayPayment = nil
            completion(outcome)
        }
        return payment
    }
}
#endif
