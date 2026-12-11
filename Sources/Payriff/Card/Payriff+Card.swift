import Foundation

extension Payriff {
    /// The running card payment; non-`nil` from `confirmCardPayment` until its result.
    static var activeCardFlow: CardPaymentFlow?

    /// Whether a payment is running: a card payment
    /// (``confirmCardPayment(_:orderId:clientSecret:from:)``) or an Apple Pay payment, from its
    /// tap until its result. While one is, another one fails with `PAYMENT_IN_PROGRESS`.
    public static var isPaymentInProgress: Bool {
        activeCardFlow != nil || activeApplePayPayment != nil
    }

    /// Looks up an order with the publishable key and the order's client secret
    /// (`GET /api/v3/client/orders/{orderId}`, CONTRACT §16.10).
    ///
    /// Use it to show the amount and the merchant name before the customer pays, or to check
    /// ``PayriffClientOrder/isPayableByCard``. It does not count toward payment limits.
    ///
    /// - Parameters:
    ///   - orderId: The order id your backend created.
    ///   - clientSecret: The order's client secret (`pr_cs_…`) from your backend.
    /// - Returns: The order.
    /// - Throws: ``PayriffError``: `NOT_CONFIGURED`, `INVALID_CONFIG` (no valid
    ///   ``PayriffConfig/publishableKey``), `INVALID_ORDER` (a blank order id or a client secret
    ///   that is not `pr_cs_…`), or a Client API error such as `UNAUTHORIZED` or
    ///   `SESSION_EXPIRED` (``PayriffError/isFatal``: create a new order).
    public static func retrieveOrder(orderId: String, clientSecret: String) async throws(PayriffError) -> PayriffClientOrder {
        try await readOrder(orderId: orderId, clientSecret: clientSecret).order
    }

    /// ``retrieveOrder(orderId:clientSecret:)`` with what the order's `mobileAttestation` asks for
    /// (CONTRACT §21.2), which ``PayriffClientOrder`` does not expose.
    ///
    /// With `preparingAttestation` (the payment view and the Apple Pay button), an order that asks
    /// for attestation and is `CREATED` or `PENDING` warms App Attest up in the background: a key
    /// is registered when the API host and the publishable key have none. The read never waits for
    /// it, and it never shows an error.
    static func readOrder(orderId: String, clientSecret: String, preparingAttestation: Bool = false) async throws(PayriffError) -> ClientAPIClient.OrderRead {
        let context = try cardContext(orderId: orderId, clientSecret: clientSecret).get()
        let attestor = services.appAttestor
        let read = try await context.client.readOrder(context.orderId).get()
        if preparingAttestation, let attestation = read.attestation, read.order.isOpen {
            attestor.prepare(challenge: attestation.challenge, orderId: context.orderId, client: context.client)
        }
        return read
    }

    /// Everything a card or Apple Pay call needs, validated (CONTRACT §16.2, §16.3).
    struct CardContext: Sendable {
        let orderId: String
        let client: ClientAPIClient
        let apiHost: String
    }

    /// The configuration, the publishable key, the client secret and the order id, or the first
    /// problem: `NOT_CONFIGURED`, `INVALID_CONFIG`, then `INVALID_ORDER`. Messages never contain
    /// the keys.
    static func cardContext(orderId: String, clientSecret: String) -> Result<CardContext, PayriffError> {
        let config: PayriffConfig
        switch currentConfiguration() {
        case .failure(let error): return .failure(error)
        case .success(let value): config = value
        }
        let publishableKey: String
        switch ClientCredentials.publishableKey(config.publishableKey) {
        case .failure(let error): return .failure(error)
        case .success(let value): publishableKey = value
        }
        let secret: String
        switch ClientCredentials.clientSecret(clientSecret) {
        case .failure(let error): return .failure(error)
        case .success(let value): secret = value
        }
        let id: String
        switch ClientCredentials.orderId(orderId) {
        case .failure(let error): return .failure(error)
        case .success(let value): id = value
        }
        let client = ClientAPIClient(
            baseURL: ClientAPIHost.baseURL(region: config.region, environment: config.environment),
            credentials: ClientCredentials(publishableKey: publishableKey, clientSecret: secret),
            appId: ClientAppID.validated(services.clientAppId()),
            transport: services.transport,
            clock: services.clock,
            logsHTTPDetails: services.isDebugBuild
        )
        return .success(CardContext(
            orderId: id,
            client: client,
            apiHost: ClientAPIHost.host(region: config.region, environment: config.environment)
        ))
    }

    /// The `VALIDATION_FAILED` error for the invalid fields of a form (CONTRACT §16.7 step 1).
    nonisolated static func validationFailed(_ fields: [PayriffCardFieldIssue]) -> PayriffError {
        PayriffError(
            code: .validationFailed,
            message: "The card details are not valid: " + fields.map(\.field.rawValue).joined(separator: ", ") + ".",
            fields: fields
        )
    }
}
