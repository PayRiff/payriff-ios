#if canImport(UIKit) && canImport(WebKit) && canImport(PassKit)
import UIKit

/// Apple's Apple Pay button for an order your server created, on a screen of your own
/// (CONTRACT §17.10), as ``PayriffCardForm`` and ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)``
/// are for cards. ``PayriffPaymentView`` shows the same button above its card form. In SwiftUI use
/// ``PayriffApplePayButtonView``.
///
/// When it appears, the button reads the order with ``Payriff/retrieveOrder(orderId:clientSecret:)``
/// and shows itself only when Apple Pay is offered (CONTRACT §17.3): ``PayriffConfig/applePay`` is
/// set and valid, the device is not compromised, the order is `CREATED` or `PENDING` with an amount
/// and a currency, whatever its payment methods (CONTRACT revision 10), and the device can pay with
/// Apple Pay (Visa or Mastercard, and mada in region `ksa`). Until then it has no size, and
/// ``onAvailabilityChange`` says when that changes.
///
/// A tap opens the Apple Pay sheet. The token is paid with Payriff's Client API; 3-D Secure, when
/// the bank asks for it, opens in the SDK's sheet after the Apple Pay sheet. ``onResult`` gets the
/// result, and `cancelled(userClosed)` when the customer closes the Apple Pay sheet without paying.
///
/// ```swift
/// let applePay = PayriffApplePayButton(orderId: orderId, clientSecret: clientSecret)
/// applePay.onAvailabilityChange = { [weak self] available in self?.orLabel.isHidden = !available }
/// applePay.onResult = { [weak self] result in self?.show(result) }   // fulfil on your server
/// stackView.addArrangedSubview(applePay)
/// ```
///
/// Your app needs the Apple Pay capability with the merchant ID of ``PayriffConfig/applePay``. Call
/// ``Payriff/configure(_:)`` first.
@available(iOSApplicationExtension, unavailable)
@MainActor
public final class PayriffApplePayButton: UIView {
    /// The id of the order this button pays, from your server.
    public private(set) var orderId: String
    private var clientSecret: String

    /// The look of the button: its type, theme, corner radius (16) and height (44). A new style
    /// applies at once.
    public var style: PayriffApplePayButtonStyle {
        didSet {
            guard style != oldValue else { return }
            paymentButton.apply(style)
            invalidateIntrinsicContentSize()
        }
    }

    /// Called on the main actor with `true` when the button shows (Apple Pay is offered for the
    /// order) and with `false` when it does not: once the order is decided, then whenever that
    /// changes.
    public var onAvailabilityChange: (@MainActor (Bool) -> Void)?

    /// Called on the main actor with the result of each Apple Pay payment, and with
    /// `cancelled(userClosed)` (the order id, status `unknown`) when the customer closes the Apple
    /// Pay sheet without paying. The result drives your UI only: fulfil the order after your
    /// server confirms it.
    public var onResult: (@MainActor (PayriffResult) -> Void)?

    /// The view controller that presents the 3-D Secure sheet. `nil`, the default, uses the
    /// top-most view controller of the button's window.
    public weak var presenter: UIViewController?

    // MARK: - State (internal for tests)

    /// Apple's button inside.
    let paymentButton = ApplePayButtonHost()
    /// The Apple Pay sheet's request while Apple Pay is offered.
    private(set) var request: ApplePayRequest?
    /// Whether an Apple Pay payment of this button runs.
    private(set) var isPaying = false
    /// A payment reached a status, or the order can no longer be paid: the button does not pay
    /// the order again.
    private(set) var isFinished = false
    /// Why the order did not load, when it is fatal: it is not read again.
    private var fatalLoadError: PayriffError?
    private var loadTask: Task<Void, Never>?
    /// Bumped for every order load, so a stale answer is dropped.
    private var loadGeneration = 0
    /// The availability last passed to ``onAvailabilityChange``.
    private var reportedAvailability: Bool?
    /// Whether the current order was decided; nothing is reported before the first decision.
    private var isDecided = false
    /// The order whose decision was logged; it is logged once per order (CONTRACT §17.3).
    private var loggedOrderId: String?
    /// What the order's `mobileAttestation` asks for (CONTRACT §21.2); the token's `/pay` sends it.
    private(set) var orderAttestation: OrderAttestation?

    /// Creates the Apple Pay button for an order your server created.
    ///
    /// - Parameters:
    ///   - orderId: The order's id.
    ///   - clientSecret: The order's client secret (`pr_cs_…`).
    ///   - style: The look. Defaults to the plain button in the automatic theme, 44 high with a
    ///     corner radius of 16.
    ///   - onAvailabilityChange: Called when the button shows or hides; see
    ///     ``onAvailabilityChange``.
    ///   - onResult: Called with each payment's result; see ``onResult``.
    public init(
        orderId: String,
        clientSecret: String,
        style: PayriffApplePayButtonStyle = PayriffApplePayButtonStyle(),
        onAvailabilityChange: (@MainActor (Bool) -> Void)? = nil,
        onResult: (@MainActor (PayriffResult) -> Void)? = nil
    ) {
        self.orderId = orderId
        self.clientSecret = clientSecret
        self.style = style
        self.onAvailabilityChange = onAvailabilityChange
        self.onResult = onResult
        super.init(frame: .zero)
        paymentButton.apply(style)
        paymentButton.isHidden = true
        paymentButton.onTap = { [weak self] in self?.pay() }
        addSubview(paymentButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Whether Apple Pay is offered: the button shows and has a size.
    var isOffered: Bool { request != nil }

    // MARK: - Size

    /// No size while Apple Pay is not offered; then the style's height, and the width you give it.
    override public var intrinsicContentSize: CGSize {
        isOffered ? CGSize(width: UIView.noIntrinsicMetric, height: paymentButton.height) : .zero
    }

    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        isOffered ? CGSize(width: size.width, height: paymentButton.height) : .zero
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        paymentButton.frame = bounds
    }

    // MARK: - Order (CONTRACT §17.3)

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        appear()
    }

    /// The button appeared: Apple Pay's configuration and the device are checked, then the order
    /// is read, unless it is decided, loading or failed for good.
    func appear() {
        guard request == nil, loadTask == nil, !isPaying, !isFinished, fatalLoadError == nil else { return }
        let config = Payriff.configuration
        // The configuration first: no order is read, and no device check runs, without Apple Pay.
        var reason = ApplePayOffer.unmetPrecondition(config: config?.applePay, isDeviceTrusted: true)
        if reason == nil, Payriff.deviceIntegrityError(allowCompromisedDevices: config?.allowCompromisedDevices ?? false) != nil {
            reason = ApplePayOffer.unmetPrecondition(config: config?.applePay, isDeviceTrusted: false)
        }
        if let reason {
            decide(.notOffered(reason))
            return
        }
        loadOrder()
    }

    private func loadOrder() {
        loadGeneration += 1
        let generation = loadGeneration
        let orderId = orderId
        let clientSecret = clientSecret
        loadTask = Task { [weak self] in
            let result: Result<ClientAPIClient.OrderRead, PayriffError>
            do throws(PayriffError) {
                // An order that asks for device attestation warms App Attest up (CONTRACT §21.2).
                result = .success(try await Payriff.readOrder(orderId: orderId, clientSecret: clientSecret, preparingAttestation: true))
            } catch {
                result = .failure(error)
            }
            self?.orderDidLoad(result, generation: generation)
        }
    }

    private func orderDidLoad(_ result: Result<ClientAPIClient.OrderRead, PayriffError>, generation: Int) {
        guard generation == loadGeneration else { return }
        loadTask = nil
        switch result {
        case .success(let read):
            orderAttestation = read.attestation
            decide(Payriff.applePayOffer(for: read.order))
        case .failure(let error):
            // A fatal error is not read again; any other is, the next time the button appears.
            if error.isFatal { fatalLoadError = error }
            decide(.notOffered("the order did not load: \(error.code.rawValue)"))
        }
    }

    /// Takes a decision: the button shows or hides, and the decision is logged once per order.
    private func decide(_ offer: ApplePayOffer) {
        if loggedOrderId != orderId {
            loggedOrderId = orderId
            Log.debug(offer.logLine)
        }
        request = offer.request
        isDecided = true
        render()
    }

    /// Pays another order: the button forgets the previous one and decides again when it is on
    /// screen. ``PayriffApplePayButtonView`` calls it when its order changes.
    func setOrder(orderId: String, clientSecret: String) {
        guard orderId != self.orderId || clientSecret != self.clientSecret else { return }
        self.orderId = orderId
        self.clientSecret = clientSecret
        // A late answer for the previous order is dropped.
        loadGeneration += 1
        loadTask = nil
        request = nil
        orderAttestation = nil
        isDecided = false
        isFinished = false
        fatalLoadError = nil
        render()
        if window != nil { appear() }
    }

    // MARK: - Pay (CONTRACT §17.6)

    /// A tap: the Apple Pay sheet for the order, then the payment of its token.
    func pay() {
        guard let request, !isPaying, !isFinished else { return }
        isPaying = true
        render()
        // The button stays alive until the outcome is delivered.
        Payriff.startApplePayPayment(
            request,
            orderId: orderId,
            clientSecret: clientSecret,
            attestation: orderAttestation,
            anchor: self,
            presenter: presenter,
            language: Payriff.defaultLanguage,
            strings: Payriff.configuration?.strings ?? PayriffStrings()
        ) { outcome in
            self.paymentDidFinish(outcome)
        }
    }

    private func paymentDidFinish(_ outcome: ApplePayPayment.Outcome) {
        isPaying = false
        let result: PayriffResult
        switch outcome {
        case .closed:
            // CONTRACT §17.8: closed without paying; the customer may tap again.
            result = .cancelled(PayriffPayment(orderId: orderId, status: .unknown), reason: .userClosed)
        case .finished(let finished):
            result = finished
            switch finished {
            case .failed(let error) where error.code == .deviceCompromised:
                // Apple Pay is no longer offered on this device.
                request = nil
            case .failed(let error) where error.isFatal || error.code == .orderNotPayable:
                isFinished = true
            case .failed:
                break
            case .success, .declined, .cancelled, .pending:
                isFinished = true
            }
        }
        render()
        onResult?(result)
    }

    // MARK: - Rendering

    /// Shows the state: the button while Apple Pay is offered, at 50% opacity while it cannot pay,
    /// and the availability to ``onAvailabilityChange`` when it changed.
    private func render() {
        let offered = isOffered
        if paymentButton.isHidden == offered {
            paymentButton.isHidden = !offered
            invalidateIntrinsicContentSize()
        }
        paymentButton.isEnabled = offered && !isPaying && !isFinished
        // Reported once decided, then on every change (also when a new order hides the button).
        guard reportedAvailability != offered, isDecided || reportedAvailability != nil else { return }
        reportedAvailability = offered
        onAvailabilityChange?(offered)
    }
}
#endif
