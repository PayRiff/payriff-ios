import Foundation

/// Whether one of the SDK's Apple Pay sheets is on screen (CONTRACT §16.0 item 4, revision 15).
/// Presenting the sheet makes the scene resign active. While it is up, the privacy covers stay
/// off on that, so the page stays visible behind Apple's sheet; entering the background still
/// covers the card form.
@MainActor
final class ApplePaySheetPresence {
    /// The SDK's own presence; tests give `ApplePayPayment` and `PayriffCardForm` their own.
    static let shared = ApplePaySheetPresence()

    /// How many SDK Apple Pay sheets are presented or being presented.
    private(set) var count = 0

    var isUp: Bool { count > 0 }

    func begin() { count += 1 }

    func end() { count = max(0, count - 1) }
}
