import Foundation

/// Apple Pay in the app (CONTRACT §17.2), set as ``PayriffConfig/applePay``.
///
/// Apple Pay needs your own merchant ID: create it in your Apple Developer account, make its Apple
/// Pay Payment Processing Certificate from the certificate signing request (CSR) Payriff gives you,
/// and add the Apple Pay capability with that merchant ID to your app in Xcode. Then:
///
/// ```swift
/// Payriff.configure(PayriffConfig(
///     publishableKey: "pr_pk_live_…",
///     applePay: PayriffApplePayConfig(merchantIdentifier: "merchant.com.example.shop")
/// ))
/// ```
///
/// ``PayriffPaymentView`` then shows the Apple Pay button above the card form (or under Pay,
/// ``PayriffPaymentViewStyle/walletPlacement``) when the order can still be paid and the device
/// can pay with it, whatever the order's payment methods
/// (CONTRACT revision 10); ``PayriffApplePayButton`` is the button alone. An invalid merchant identifier does not make the configuration invalid: ``Payriff/configure(_:)``
/// logs a warning, Apple Pay stays off and card payments work as usual. Merchant identifiers are
/// not secret.
public struct PayriffApplePayConfig: Sendable, Hashable {
    /// Your merchant ID (`merchant.…`), the one in the app's
    /// `com.apple.developer.in-app-payments` entitlement. Trimmed; it must start with `merchant.`
    /// (lower case), have at least one more character and no white space or control character.
    public var merchantIdentifier: String

    /// The label of the total line in the Apple Pay sheet ("Pay <merchant name>"). `nil`, the
    /// default, uses the order's merchant name, then your app's display name. Trimmed; blank
    /// counts as `nil`.
    public var merchantName: String?

    /// Creates an Apple Pay configuration.
    ///
    /// - Parameters:
    ///   - merchantIdentifier: Your merchant ID (`merchant.…`) from the app's Apple Pay capability.
    ///   - merchantName: The label of the Apple Pay sheet's total line, or `nil` for the order's
    ///     merchant name, then your app's display name.
    public init(merchantIdentifier: String, merchantName: String? = nil) {
        self.merchantIdentifier = merchantIdentifier
        self.merchantName = merchantName
    }

    /// The prefix of every Apple Pay merchant identifier.
    static let merchantIdentifierPrefix = "merchant."

    /// The merchant identifier without surrounding white space, or why it is invalid
    /// (`wallet.json` → `applePayMerchantIdentifiers`). The reason never contains the identifier.
    var validatedMerchantIdentifier: Result<String, ApplePayConfigProblem> {
        let identifier = merchantIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.hasPrefix(Self.merchantIdentifierPrefix), identifier.count > Self.merchantIdentifierPrefix.count else {
            return .failure(ApplePayConfigProblem("merchantIdentifier must be your Apple Pay merchant ID (merchant.…, in lower case)."))
        }
        let forbidden = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard !identifier.unicodeScalars.contains(where: forbidden.contains) else {
            return .failure(ApplePayConfigProblem("merchantIdentifier must not contain white space or control characters."))
        }
        return .success(identifier)
    }

    /// How the configuration appears in ``PayriffConfig``'s description: the merchant identifier,
    /// or `invalid`.
    var describedValue: String {
        (try? validatedMerchantIdentifier.get()) ?? "invalid"
    }
}

/// Why a ``PayriffApplePayConfig`` is invalid; ``Payriff/configure(_:)`` logs it as
/// `Invalid Apple Pay configuration: <reason>` (CONTRACT §17.2).
struct ApplePayConfigProblem: Error, Sendable, Equatable {
    let reason: String

    init(_ reason: String) {
        self.reason = reason
    }
}
