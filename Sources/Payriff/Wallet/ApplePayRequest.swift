import Foundation
#if canImport(PassKit)
import PassKit
#endif

/// The request of the Apple Pay sheet for one order (CONTRACT §17.4, §17.6, `wallet.json` →
/// `applePayRequests`): the merchant identifier from the configuration, the region's country, the
/// order's currency, and one total line with the merchant name and the order's amount. Visa and
/// Mastercard with 3-D Secure, and mada first in region `ksa` (CONTRACT §19.4); no shipping and no
/// contact fields.
struct ApplePayRequest: Equatable, Sendable {
    /// The merchant identifier of ``PayriffApplePayConfig``, trimmed.
    let merchantIdentifier: String
    /// `AZ` in region ``PayriffRegion/az``, `SA` in region ``PayriffRegion/ksa``.
    let countryCode: String
    /// The order's currency, trimmed and upper-cased.
    let currencyCode: String
    /// The label of the total line: the merchant name (``merchantName(config:order:appName:)``).
    let label: String
    /// The amount of the total line: the order's amount with two decimals and `.` (`10.50`).
    let amount: String

    /// The payment networks of the request's region, in `wallet.json`'s names
    /// (``PayriffRegion/applePayNetworkNames``).
    var networkNames: [String] { region.applePayNetworkNames }

    /// The region of ``countryCode``.
    var region: PayriffRegion {
        PayriffRegion.allCases.first { $0.countryCode == countryCode } ?? .az
    }

    /// The merchant capabilities, in `wallet.json`'s names.
    static let capabilityNames = ["threeDSecure"]

    /// The label of the total line (CONTRACT §17.4): the configuration's merchant name, else the
    /// order's, else the app's display name. Each is trimmed and skipped when blank.
    static func merchantName(config: PayriffApplePayConfig, order: PayriffClientOrder, appName: String?) -> String {
        [config.merchantName, order.merchantName, appName].lazy.compactMap(ResponseParser.nonBlank).first ?? ""
    }
}

extension PayriffRegion {
    /// The ISO country of the region's payments (CONTRACT §17.4).
    var countryCode: String {
        switch self {
        case .az: return "AZ"
        case .ksa: return "SA"
        }
    }

    /// The region's Apple Pay networks, in `wallet.json`'s names (CONTRACT §17.4, §19.4,
    /// `wallet.json` → `applePayNetworks`): Visa and Mastercard, as for cards, and mada first in
    /// region `ksa`, whose country code `SA` mada needs.
    var applePayNetworkNames: [String] {
        switch self {
        case .az: return ["visa", "masterCard"]
        case .ksa: return ["mada", "visa", "masterCard"]
        }
    }
}

/// The app's name for the Apple Pay sheet when neither the configuration nor the order has a
/// merchant name (CONTRACT §17.4): `CFBundleDisplayName`, then `CFBundleName`, each trimmed and
/// skipped when blank.
enum AppDisplayName {
    static func resolve(displayName: String?, bundleName: String?) -> String? {
        ResponseParser.nonBlank(displayName) ?? ResponseParser.nonBlank(bundleName)
    }

    /// The name of the running app.
    static var current: String? {
        let bundle = Bundle.main
        return resolve(
            displayName: bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            bundleName: bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
        )
    }
}

/// Whether Apple Pay is offered for an order (CONTRACT §17.3, `wallet.json` → `availability`) and,
/// when it is, the request of its sheet.
///
/// Apple Pay is offered only when all of these hold, checked in this order:
/// 1. ``PayriffConfig/applePay`` is set and valid;
/// 2. the device is not compromised (CONTRACT §16.16);
/// 3. the order is `CREATED` or `PENDING` and has an amount and a currency for the sheet. Its
///    payment methods are not checked (CONTRACT revision 10): the merchant's configuration alone
///    decides, and whether Payriff takes the token at `/pay` is the backend's matter;
/// 4. the device can pay with the region's networks through Apple Pay (Visa or Mastercard, and mada
///    in region `ksa`), with 3-D Secure.
enum ApplePayOffer: Equatable, Sendable {
    /// Apple Pay is offered with this request.
    case offered(ApplePayRequest)
    /// Apple Pay is not offered; the first condition that failed, for the log.
    case notOffered(String)

    /// The request when offered.
    var request: ApplePayRequest? {
        if case .offered(let request) = self { return request }
        return nil
    }

    /// The decision's `debug` line (CONTRACT §17.3): `Apple Pay offered: true`, or
    /// `Apple Pay offered: false (<first failed condition>)`.
    var logLine: String {
        switch self {
        case .offered: return "Apple Pay offered: true"
        case .notOffered(let reason): return "Apple Pay offered: false (\(reason))"
        }
    }

    /// The first failed condition that does not need the order (items 1 and 2), or `nil`.
    static func unmetPrecondition(config: PayriffApplePayConfig?, isDeviceTrusted: Bool) -> String? {
        guard let config else { return "no Apple Pay configuration" }
        guard case .success = config.validatedMerchantIdentifier else { return "invalid Apple Pay configuration" }
        guard isDeviceTrusted else { return "the device is compromised" }
        return nil
    }

    /// Decides for `order`. `canMakePayments` (PassKit) runs only when every other condition holds.
    static func decide(
        config: PayriffApplePayConfig?,
        region: PayriffRegion,
        isDeviceTrusted: Bool,
        order: PayriffClientOrder,
        canMakePayments: () -> Bool,
        appName: () -> String?
    ) -> ApplePayOffer {
        if let reason = unmetPrecondition(config: config, isDeviceTrusted: isDeviceTrusted) { return .notOffered(reason) }
        guard let config, case .success(let merchantIdentifier) = config.validatedMerchantIdentifier else {
            return .notOffered("invalid Apple Pay configuration")
        }
        guard order.status == .created || order.status == .pending else {
            return .notOffered("the order's status is \(order.status.rawValue)")
        }
        guard let amount = order.amount, let currency = ResponseParser.nonBlank(order.currency) else {
            return .notOffered("the order has no amount or currency")
        }
        guard canMakePayments() else {
            return .notOffered("this device cannot pay with Apple Pay (\(region == .ksa ? "mada, Visa or Mastercard" : "Visa or Mastercard"), 3-D Secure)")
        }
        return .offered(ApplePayRequest(
            merchantIdentifier: merchantIdentifier,
            countryCode: region.countryCode,
            currencyCode: currency.uppercased(),
            label: ApplePayRequest.merchantName(config: config, order: order, appName: appName()),
            amount: PaymentAmount.text(amount)
        ))
    }
}

#if canImport(PassKit)
extension PayriffRegion {
    /// The region's Apple Pay networks (CONTRACT §17.4, §19.4): `[.visa, .masterCard]`, and
    /// `[.mada, .visa, .masterCard]` in region `ksa`.
    var applePayNetworks: [PKPaymentNetwork] {
        switch self {
        case .az: return [.visa, .masterCard]
        case .ksa: return [.mada, .visa, .masterCard]
        }
    }
}

extension ApplePayRequest {
    /// The payment networks of the request's region (``PayriffRegion/applePayNetworks``).
    var supportedNetworks: [PKPaymentNetwork] { region.applePayNetworks }
    /// The merchant capabilities: 3-D Secure.
    static var merchantCapabilities: PKMerchantCapability { [.threeDSecure] }

    /// The PassKit request: one `.final` total line whose amount is ``amount`` read with
    /// `NSDecimalNumber(string:)` in the POSIX locale; no shipping, billing or contact fields.
    func paymentRequest() -> PKPaymentRequest {
        let request = PKPaymentRequest()
        request.merchantIdentifier = merchantIdentifier
        request.countryCode = countryCode
        request.currencyCode = currencyCode
        request.supportedNetworks = supportedNetworks
        request.merchantCapabilities = Self.merchantCapabilities
        request.paymentSummaryItems = [
            PKPaymentSummaryItem(label: label, amount: NSDecimalNumber(string: amount, locale: NSLocale(localeIdentifier: "en_US_POSIX")), type: .final),
        ]
        request.requiredShippingContactFields = []
        request.requiredBillingContactFields = []
        return request
    }
}
#endif
