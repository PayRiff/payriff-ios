#if canImport(UIKit) && canImport(WebKit) && canImport(PassKit) && canImport(SwiftUI)
import SwiftUI
import UIKit

/// Apple's Apple Pay button for an order your server created, in SwiftUI (CONTRACT §17.10):
/// ``PayriffApplePayButton`` as a SwiftUI view.
///
/// It reads the order when it appears and shows itself only when Apple Pay is offered; until then
/// it has no size, and `onAvailabilityChange` says when that changes. A tap opens the Apple Pay
/// sheet and the result goes to `onResult`, also `cancelled(userClosed)` when the customer closes
/// the sheet without paying.
///
/// ```swift
/// @State private var offersApplePay = false
///
/// VStack {
///     PayriffApplePayButtonView(
///         orderId: order.orderId,
///         clientSecret: order.clientSecret,
///         onAvailabilityChange: { offersApplePay = $0 }
///     ) { result in
///         handle(result)   // fulfil the order on your server
///     }
///     if offersApplePay { Text("Or pay by card") }
///     PayriffCardFormView(form)
/// }
/// ```
///
/// A new `orderId` or `clientSecret` makes the button read the new order; a new `style` applies at
/// once.
@available(iOSApplicationExtension, unavailable)
@MainActor
public struct PayriffApplePayButtonView: UIViewRepresentable {
    let orderId: String
    let clientSecret: String
    let style: PayriffApplePayButtonStyle
    let onAvailabilityChange: (@MainActor (Bool) -> Void)?
    let onResult: @MainActor (PayriffResult) -> Void

    /// Creates the Apple Pay button for an order your server created.
    ///
    /// - Parameters:
    ///   - orderId: The order's id.
    ///   - clientSecret: The order's client secret (`pr_cs_…`).
    ///   - style: The look. Defaults to the plain button in the automatic theme, 44 high with a
    ///     corner radius of 16.
    ///   - onAvailabilityChange: Called with `true` when the button shows and `false` when it
    ///     does not, once the order is decided and whenever that changes.
    ///   - onResult: Called with each payment's result, and with `cancelled(userClosed)` when the
    ///     customer closes the Apple Pay sheet without paying. The result drives your UI only:
    ///     fulfil the order after your server confirms it.
    public init(
        orderId: String,
        clientSecret: String,
        style: PayriffApplePayButtonStyle = PayriffApplePayButtonStyle(),
        onAvailabilityChange: (@MainActor (Bool) -> Void)? = nil,
        onResult: @escaping @MainActor (PayriffResult) -> Void
    ) {
        self.orderId = orderId
        self.clientSecret = clientSecret
        self.style = style
        self.onAvailabilityChange = onAvailabilityChange
        self.onResult = onResult
    }

    public func makeUIView(context: Context) -> PayriffApplePayButton {
        PayriffApplePayButton(
            orderId: orderId,
            clientSecret: clientSecret,
            style: style,
            onAvailabilityChange: onAvailabilityChange,
            onResult: onResult
        )
    }

    public func updateUIView(_ uiView: PayriffApplePayButton, context: Context) {
        configure(uiView)
    }

    /// Gives `button` this view's order, style and handlers.
    func configure(_ button: PayriffApplePayButton) {
        button.onAvailabilityChange = onAvailabilityChange
        button.onResult = onResult
        button.style = style
        button.setOrder(orderId: orderId, clientSecret: clientSecret)
    }

    /// No size while Apple Pay is not offered; then the proposed width and the style's height.
    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: PayriffApplePayButton, context: Context) -> CGSize? {
        Self.fittingSize(of: uiView, proposedWidth: proposal.width)
    }

    /// `.zero` while Apple Pay is not offered; then `proposedWidth` (320 without a finite one) and
    /// the button's height.
    static func fittingSize(of button: PayriffApplePayButton, proposedWidth: CGFloat?) -> CGSize {
        guard button.isOffered else { return .zero }
        let width = proposedWidth.map { $0.isFinite ? $0 : 320 } ?? 320
        return CGSize(width: width, height: button.paymentButton.height)
    }
}
#endif
