/// How a payment of ``PayriffPaymentView`` is paid (CONTRACT §18.5), as
/// ``PayriffPaymentView/onPaymentStarted`` reports it.
public enum PayriffPaymentMethod: String, Sendable, Hashable, Codable, CaseIterable {
    /// The card form and the Pay button.
    case card = "CARD"
    /// The Apple Pay button.
    case applePay = "APPLE_PAY"
    /// Google Pay, which the Android and Flutter SDKs report. The iOS SDK never does.
    case googlePay = "GOOGLE_PAY"
}
