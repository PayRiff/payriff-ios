#if canImport(UIKit) && canImport(WebKit) && canImport(SwiftUI)
import SwiftUI
import UIKit

/// Payriff's ready-made card payment screen for SwiftUI (CONTRACT §16.14): ``PayriffPaymentView``
/// as a SwiftUI view.
///
/// It shows the card form, a Pay button with the order's amount, the card badges, "Proceed
/// securely by PCI DSS" and "Powered by Payriff", like the card part of Payriff's hosted payment
/// page. It reads the order when it appears; Pay runs
/// ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)`` and passes the result to
/// `onResult`, which also gets a fatal error that ends the order, once. On a compromised device
/// (CONTRACT §16.16) it does not read the order, keeps Pay disabled and passes
/// `failed(DEVICE_COMPROMISED)` to `onResult` once. With ``PayriffConfig/applePay`` set, the Apple
/// Pay button shows above the card form, or under Pay (``PayriffPaymentViewStyle/walletPlacement``),
/// as soon as the device can pay with Apple Pay, disabled until the order is read; it stays when
/// the order can still be paid (CONTRACT §17.3, §17.9, §20); its result goes to `onResult` too.
///
/// Show it as a whole screen, for example as a navigation destination or in a sheet. It fills the
/// screen, pads the safe area itself and scrolls when the keyboard is up:
///
/// ```swift
/// PayriffPaymentScreen(orderId: order.id, clientSecret: order.clientSecret) { result in
///     self.result = result   // fulfil the order on your server
///     path.removeLast()
/// }
/// .navigationBarTitleDisplayMode(.inline)
/// ```
///
/// For a sheet as tall as the screen's content, see ``onFittingHeightChange(_:)``.
///
/// A new `orderId` or `clientSecret` makes the screen read the new order; a new `style`,
/// `language` or `strings` applies at once and keeps what the customer typed. `onPaymentStarted`,
/// `onOrderLoaded` and `onLoadFailed` tell your app what the screen does (CONTRACT §18.5), as
/// ``PayriffPaymentView/onPaymentStarted``, ``PayriffPaymentView/onOrderLoaded`` and
/// ``PayriffPaymentView/onLoadFailed`` do.
@available(iOSApplicationExtension, unavailable)
@MainActor
public struct PayriffPaymentScreen: View {
    let orderId: String
    let clientSecret: String
    let language: PayriffLanguage?
    let style: PayriffPaymentViewStyle
    let strings: PayriffStrings
    let onPaymentStarted: (@MainActor (PayriffPaymentMethod) -> Void)?
    let onOrderLoaded: (@MainActor (PayriffClientOrder) -> Void)?
    let onLoadFailed: (@MainActor (PayriffError) -> Void)?
    let onResult: @MainActor (PayriffResult) -> Void
    /// The action of ``onFittingHeightChange(_:)``.
    private(set) var fittingHeightAction: (@MainActor (CGFloat) -> Void)?

    /// Creates the payment screen for an order your server created.
    ///
    /// - Parameters:
    ///   - orderId: The order's id.
    ///   - clientSecret: The order's client secret (`pr_cs_…`).
    ///   - language: The language of the screen, or `nil` for the configured or device language.
    ///   - style: The look. Defaults to the card part of Payriff's hosted payment page.
    ///   - strings: Your texts for the screen and the sheets it opens
    ///     (``PayriffPaymentView/strings``). Defaults to none: the built-in texts.
    ///   - onPaymentStarted: Called once per payment attempt when it starts, before anything is
    ///     sent or the Apple Pay sheet opens.
    ///   - onOrderLoaded: Called with the order after every successful read of it.
    ///   - onLoadFailed: Called when the screen gets no order: a failed read of the order, or
    ///     `DEVICE_COMPROMISED`.
    ///   - onResult: Called with each payment's result, and once with a fatal error
    ///     (``PayriffError/isFatal``) or with `DEVICE_COMPROMISED`. The result drives your UI
    ///     only: fulfil the order after your server confirms it.
    public init(
        orderId: String,
        clientSecret: String,
        language: PayriffLanguage? = nil,
        style: PayriffPaymentViewStyle = PayriffPaymentViewStyle(),
        strings: PayriffStrings = PayriffStrings(),
        onPaymentStarted: (@MainActor (PayriffPaymentMethod) -> Void)? = nil,
        onOrderLoaded: (@MainActor (PayriffClientOrder) -> Void)? = nil,
        onLoadFailed: (@MainActor (PayriffError) -> Void)? = nil,
        onResult: @escaping @MainActor (PayriffResult) -> Void
    ) {
        self.orderId = orderId
        self.clientSecret = clientSecret
        self.language = language
        self.style = style
        self.strings = strings
        self.onPaymentStarted = onPaymentStarted
        self.onOrderLoaded = onOrderLoaded
        self.onLoadFailed = onLoadFailed
        self.onResult = onResult
    }

    public var body: some View {
        PaymentViewRepresentable(screen: self)
            // The view adds the safe area to its padding and makes room for the keyboard itself,
            // so its background reaches the screen's edges.
            .ignoresSafeArea()
    }

    /// Calls `action` with the screen's fitting height: the height it needs at its width to show
    /// all of its content without scrolling, not counting the safe area
    /// (``PayriffPaymentView/fittingHeight(forWidth:)``). It is called after the first layout and
    /// whenever the height changes, for example when an error line appears or the text size
    /// changes.
    ///
    /// A sheet's `.height` detent is a height within the sheet's safe area, so with this value the
    /// sheet fits the content exactly. With the keyboard up the content still scrolls.
    ///
    /// ```swift
    /// @State private var sheetHeight: CGFloat?
    ///
    /// .sheet(isPresented: $showsPayment) {
    ///     PayriffPaymentScreen(orderId: order.orderId, clientSecret: order.clientSecret) { result in
    ///         showsPayment = false
    ///         handle(result)
    ///     }
    ///     .onFittingHeightChange { sheetHeight = $0 }
    ///     // Full height until the screen reports its height.
    ///     .presentationDetents([sheetHeight.map { .height($0) } ?? .large])
    /// }
    /// ```
    public func onFittingHeightChange(_ action: @escaping @MainActor (CGFloat) -> Void) -> PayriffPaymentScreen {
        var screen = self
        screen.fittingHeightAction = action
        return screen
    }

    /// A payment view for this screen.
    func makeView() -> PayriffPaymentView {
        let view = PayriffPaymentView(orderId: orderId, clientSecret: clientSecret, language: language, style: style, strings: strings, onResult: onResult)
        view.onPaymentStarted = onPaymentStarted
        view.onOrderLoaded = onOrderLoaded
        view.onLoadFailed = onLoadFailed
        return view
    }

    /// Gives `view` this screen's order, language, style, texts, handlers and fitting height action.
    func configure(_ view: PayriffPaymentView) {
        view.setOrder(orderId: orderId, clientSecret: clientSecret)
        view.language = language
        view.style = style
        view.strings = strings
        view.onPaymentStarted = onPaymentStarted
        view.onOrderLoaded = onOrderLoaded
        view.onLoadFailed = onLoadFailed
        view.onResult = onResult
        view.onFittingHeightChange = fittingHeightAction
    }
}

@available(iOSApplicationExtension, unavailable)
@MainActor
private struct PaymentViewRepresentable: UIViewRepresentable {
    let screen: PayriffPaymentScreen

    func makeUIView(context: Context) -> PayriffPaymentView {
        screen.makeView()
    }

    func updateUIView(_ view: PayriffPaymentView, context: Context) {
        screen.configure(view)
    }
}
#endif
