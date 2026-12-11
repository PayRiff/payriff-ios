import Foundation
import Payriff

/// The example app's settings, read from Info.plist. Debug builds fill them from the git-ignored
/// `Example/Config/Secrets.xcconfig`. There is no secret key: orders come from your server.
struct ExampleSettings: Equatable {
    var environment: PayriffEnvironment
    /// `az` (`api.payriff.com`) or `ksa` (`api.gccpay.sa`, which has no sandbox); `PAYRIFF_REGION`
    /// `sa`, the name of 1.1, also gives `ksa`.
    var region: PayriffRegion
    /// The publishable key (`pr_pk_live_…`).
    var publishableKey: String
    /// The Apple Pay merchant ID (`merchant.…`, `PAYRIFF_APPLE_PAY_MERCHANT_ID`); empty: no Apple Pay.
    var applePayMerchantId: String = ""

    /// The values baked into the app from the xcconfig files.
    static func fromInfoPlist(_ bundle: Bundle = .main) -> ExampleSettings {
        func value(_ key: String) -> String {
            (bundle.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ExampleSettings(
            environment: PayriffEnvironment(rawValue: value("PayriffEnvironment").lowercased()) ?? .sandbox,
            region: PayriffRegion(rawValue: value("PayriffRegion").lowercased()) ?? .az,
            publishableKey: value("PayriffPublishableKey"),
            applePayMerchantId: value("PayriffApplePayMerchantId")
        )
    }

    var hasPublishableKey: Bool { !publishableKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Apple Pay with the configured merchant ID, or `nil` when there is none. The payment view
    /// then shows the Apple Pay button for orders that accept Apple Pay; the app needs the Apple Pay
    /// capability with this merchant ID (see the README).
    var applePay: PayriffApplePayConfig? {
        let merchantId = applePayMerchantId.trimmingCharacters(in: .whitespacesAndNewlines)
        return merchantId.isEmpty ? nil : PayriffApplePayConfig(merchantIdentifier: merchantId)
    }

    /// The SDK configuration for these settings, in the device language. The example always logs:
    /// Debug builds write the SDK log to `Documents/payriff-sdk.log`.
    var config: PayriffConfig {
        PayriffConfig(
            publishableKey: hasPublishableKey ? publishableKey : nil,
            environment: environment,
            region: region,
            enableLogging: true,
            applePay: applePay
        )
    }
}
