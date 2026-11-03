import Foundation

/// An order as the Client API returns it to the app (`GET /api/v3/client/orders/{orderId}`,
/// CONTRACT §16.10), from ``Payriff/retrieveOrder(orderId:clientSecret:)``.
public struct PayriffClientOrder: Sendable, Hashable {
    /// The order's Apple Pay object, as Payriff returns it (CONTRACT §17.3). The SDK takes the
    /// merchant identifier from ``PayriffConfig/applePay``, not from here.
    public struct ApplePay: Sendable, Hashable {
        /// The merchant identifier Payriff knows for the order, as Payriff returned it.
        public let merchantIdentifier: String?

        /// Creates the object, for example to stub lookups in your tests.
        public init(merchantIdentifier: String? = nil) {
            self.merchantIdentifier = merchantIdentifier
        }
    }

    /// The order's Google Pay object, as Payriff returns it (CONTRACT §17.3). Native iOS has no
    /// Google Pay; the values are parsed as the web SDK does.
    public struct GooglePay: Sendable, Hashable {
        /// The payment gateway of Google Pay's tokenization, as Payriff returned it.
        public let gateway: String?
        /// The gateway's merchant id, as Payriff returned it.
        public let gatewayMerchantId: String?

        /// Creates the object, for example to stub lookups in your tests.
        public init(gateway: String? = nil, gatewayMerchantId: String? = nil) {
            self.gateway = gateway
            self.gatewayMerchantId = gatewayMerchantId
        }
    }

    /// The order id.
    public let orderId: String
    /// The amount, compared and written exactly.
    public let amount: Decimal?
    /// The ISO currency code, such as `AZN`.
    public let currency: String?
    /// The order description.
    public let description: String?
    /// The merchant's display name.
    public let merchantName: String?
    /// The normalized order status.
    public let status: PayriffPaymentStatus
    /// The status string exactly as Payriff returned it.
    public let rawStatus: String?
    /// The order's language, when Payriff returned a supported one.
    public let language: PayriffLanguage?
    /// The payment methods the order accepts, such as `CARD`, `APPLE_PAY` or `GOOGLE_PAY`.
    public let paymentMethods: [String]
    /// The order's `applePay` object, when Payriff returned one.
    public let applePay: ApplePay?
    /// The order's `googlePay` object, when Payriff returned one.
    public let googlePay: GooglePay?

    /// Whether the order can be paid by card now: its status is `CREATED` or `PENDING` and
    /// `CARD` is one of its payment methods. ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)``
    /// returns `failed(ORDER_NOT_PAYABLE)` otherwise.
    public var isPayableByCard: Bool {
        isOpen && paymentMethods.contains("CARD")
    }

    /// Whether the order can be paid with Apple Pay now: its status is `CREATED` or `PENDING` and
    /// `APPLE_PAY`, exactly, is one of its payment methods (CONTRACT §17.3). `CARD` is not needed.
    var isPayableByApplePay: Bool {
        isOpen && paymentMethods.contains(WalletMethod.applePay.rawValue)
    }

    /// Whether the status still lets the order be paid: `CREATED` or `PENDING`.
    private var isOpen: Bool {
        status == .created || status == .pending
    }

    /// Creates an order value, for example to stub lookups in your tests.
    public init(
        orderId: String,
        amount: Decimal? = nil,
        currency: String? = nil,
        description: String? = nil,
        merchantName: String? = nil,
        status: PayriffPaymentStatus,
        rawStatus: String? = nil,
        language: PayriffLanguage? = nil,
        paymentMethods: [String] = [],
        applePay: ApplePay? = nil,
        googlePay: GooglePay? = nil
    ) {
        self.orderId = orderId
        self.amount = amount
        self.currency = currency
        self.description = description
        self.merchantName = merchantName
        self.status = status
        self.rawStatus = rawStatus
        self.language = language
        self.paymentMethods = paymentMethods
        self.applePay = applePay
        self.googlePay = googlePay
    }
}
