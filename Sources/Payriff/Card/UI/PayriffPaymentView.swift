#if canImport(UIKit) && canImport(WebKit)
import UIKit

/// Payriff's ready-made card payment screen (CONTRACT §16.14), like the card part of Payriff's
/// hosted payment page (pay.payriff.com). In SwiftUI use ``PayriffPaymentScreen``.
///
/// It shows ``PayriffCardForm``, a Pay button with the order's amount ("Pay 1.02 AZN"), the
/// Mastercard and Visa badges, "Proceed securely by PCI DSS" and "Powered by Payriff", on the
/// page's background. When it appears it reads the order with
/// ``Payriff/retrieveOrder(orderId:clientSecret:)``. Pay runs
/// ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)`` and passes the result to
/// ``onResult``.
///
/// The Pay button is disabled while the order loads, when the order cannot be paid by card or did
/// not load (an error line under the button says why), while the form is incomplete and while
/// paying; a spinner replaces its title meanwhile. A fatal error, such as an expired client
/// secret, also goes to ``onResult``, once.
///
/// When the view appears it also checks the device (CONTRACT §16.16). On a jailbroken device, or
/// when a hooking tool such as Frida or, in an App Store or TestFlight build, a debugger is found,
/// it says that card payments aren't available on this device, keeps Pay disabled, does not read
/// the order and passes `failed(DEVICE_COMPROMISED)` to ``onResult`` once, unless
/// ``PayriffConfig/allowCompromisedDevices`` is on in a debug build.
///
/// With ``PayriffConfig/applePay`` set, the view shows Apple's Apple Pay button above the card
/// form, and "Or pay by card" under it, as soon as it appears on a device that can pay with Apple
/// Pay; until the order is read the button is disabled at 50% opacity (CONTRACT §20.3). The order
/// then enables it when it can still be paid, whatever its payment methods, or hides it with the
/// divider (CONTRACT §17.3, §17.9). The button is in its place at once, without animation, and as
/// tall as the Pay button (CONTRACT §20); ``PayriffPaymentViewStyle/walletPlacement`` can put it
/// under Pay instead. The button opens the Apple Pay
/// sheet; its result goes to ``onResult`` like a card payment's. Closing the sheet without paying
/// reports nothing: the customer can try again or pay by card. Without Apple Pay the layout is
/// unchanged.
///
/// Give it the whole screen: it adds the safe area to its padding, scrolls when the keyboard is up
/// and keeps the footer at the bottom when there is room. Call ``Payriff/configure(_:)`` first.
///
/// ```swift
/// let paymentView = PayriffPaymentView(orderId: orderId, clientSecret: clientSecret) { [weak self] result in
///     self?.show(result)   // fulfil the order on your server
/// }
/// paymentView.frame = view.bounds
/// paymentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
/// view.addSubview(paymentView)
/// ```
///
/// To make a sheet as tall as the view, return ``fittingHeight(forWidth:)`` from a custom detent
/// and invalidate the detents in ``onFittingHeightChange``.
///
/// ``PayriffPaymentViewStyle`` changes the colours, sizes and corner smoothing and hides the badges,
/// the secure line, the footer or the form's labels; ``strings`` replaces any text. ``onPaymentStarted``,
/// ``onOrderLoaded`` and ``onLoadFailed`` tell your app what the view does (CONTRACT §18.5). The view
/// follows the layout direction (CONTRACT §18.7, §19.3): it is mirrored in a right-to-left layout
/// and always in Arabic, while the card number, the expiry and the CVC stay left to right.
/// ``PayriffCardForm`` and ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)`` remain
/// available to build your own screen.
@available(iOSApplicationExtension, unavailable)
@MainActor
public final class PayriffPaymentView: UIView {
    /// The id of the order this view pays, from your server.
    public private(set) var orderId: String
    private var clientSecret: String

    /// The language of the view and its form. `nil` uses ``PayriffConfig/language``, then the
    /// device language.
    public var language: PayriffLanguage? {
        didSet {
            guard language != oldValue else { return }
            form.language = language
            applyTexts()
        }
    }

    /// The look of the view and of its form. A new style applies at once and keeps what the
    /// customer typed.
    public var style: PayriffPaymentViewStyle {
        didSet {
            guard style != oldValue else { return }
            applyStyle()
        }
    }

    /// Your texts for this view, its card form and the sheets it opens (CONTRACT §18.6). They win
    /// over ``PayriffConfig/strings``; a text set in neither keeps the built-in one in the view's
    /// language. New texts apply at once.
    public var strings: PayriffStrings {
        didSet {
            guard strings != oldValue else { return }
            form.viewStrings = strings
            applyTexts()
        }
    }

    /// Called on the main actor with the result of each payment attempt, and once with a fatal
    /// error that ends the order (``PayriffError/isFatal``), for example an expired client secret,
    /// or with `DEVICE_COMPROMISED` on a compromised device.
    /// The result drives your UI only: fulfil the order after your server confirms it.
    public var onResult: (@MainActor (PayriffResult) -> Void)?

    /// Called on the main actor once per payment attempt, when it starts (CONTRACT §18.5): for a
    /// card, when Pay is tapped with a complete form, before anything is sent; for Apple Pay, when
    /// its button is tapped, before its sheet opens. The attempt's result goes to ``onResult``.
    public var onPaymentStarted: (@MainActor (PayriffPaymentMethod) -> Void)?

    /// Called on the main actor with the order after every successful read of the order, also
    /// when the order cannot be paid by card (CONTRACT §18.5).
    public var onOrderLoaded: (@MainActor (PayriffClientOrder) -> Void)?

    /// Called on the main actor when the view gets no order (CONTRACT §18.5): with the error of a
    /// failed read of the order, or with `DEVICE_COMPROMISED` on a compromised device, where the
    /// view does not read the order. A fatal error also goes to ``onResult``, once, right after.
    public var onLoadFailed: (@MainActor (PayriffError) -> Void)?

    /// The view controller that presents the 3-D Secure sheet. `nil`, the default, uses the
    /// top-most view controller of the view's window.
    public weak var presenter: UIViewController?

    /// Called on the main actor, during layout, with ``fittingHeight(forWidth:)`` at the view's
    /// width: after the first layout, then whenever it changes, for example when an error line
    /// appears, the text size or the style changes, or the view gets another width. A sheet sized
    /// to the view invalidates its detents here:
    ///
    /// ```swift
    /// paymentView.onFittingHeightChange = { [weak sheet] _ in
    ///     sheet?.animateChanges { sheet?.invalidateDetents() }
    /// }
    /// ```
    public var onFittingHeightChange: (@MainActor (CGFloat) -> Void)?

    // MARK: - Parts (internal for tests)

    let form: PayriffCardForm
    /// Apple's Apple Pay button, above the form or under Pay (the style's wallet placement), while
    /// Apple Pay is offered (CONTRACT §17.9, §20.1).
    let applePayButton = ApplePayButtonHost()
    /// "Or pay by card" under the Apple Pay button above the form.
    let walletDivider = WalletDividerView()
    let payButton = PaymentViewPayButton()
    /// Why the order cannot be paid, under the Pay button; hidden while there is no reason.
    let errorLabel = UILabel()
    /// The Mastercard and Visa badges, centred.
    let badgesView = UIView()
    let badgesRow = UIStackView()
    /// The badges, in ``PaymentViewAsset/badges`` order; each draws its frame (CONTRACT §18.4).
    private(set) var badgeViews: [PaymentViewBadgeView] = []
    /// The lock and "Proceed securely by PCI DSS", centred.
    let secureView = UIView()
    let lockView = PaymentViewLockView()
    let secureLabel = UILabel()
    /// "Powered by" with the Payriff logo in place of the word "Payriff".
    let poweredByLabel = UILabel()
    let scrollView = UIScrollView()
    private let contentView = PaymentViewContentView()
    /// The Apple Pay button and its divider, the form, the Pay button, the error line, the badges
    /// and the secure line, in the order of the style's wallet placement
    /// (``PaymentViewLayout/order(_:)``).
    let contentStack = UIStackView()
    /// Make the Apple Pay button as tall as Pay while it shows and its style has no height
    /// (CONTRACT §20.2); see ``updateWalletHeight()``.
    private(set) var walletHeightConstraints: [NSLayoutConstraint] = []

    /// The order, the form and the payment, and the rules for what the view shows.
    private(set) var state: PaymentViewState

    private var loadTask: Task<Void, Never>?
    /// Bumped for every order load, so a stale answer is dropped.
    private var loadGeneration = 0
    /// How much of the view the keyboard covers, from the bottom.
    private(set) var keyboardOverlap: CGFloat = 0
    private var keyboardObservers: [any NSObjectProtocol] = []
    /// The fitting height last passed to ``onFittingHeightChange``.
    private var reportedFittingHeight: CGFloat?
    /// The order whose Apple Pay decision was logged; it is logged once per order (CONTRACT §17.3).
    private var loggedApplePayOrderId: String?
    /// What the loaded order's `mobileAttestation` asks for (CONTRACT §21.2): an Apple Pay payment
    /// sends it with the token. A card payment reads the order again and takes it from there.
    private(set) var orderAttestation: OrderAttestation?

    /// Whether the view forces a right-to-left layout because its language is Arabic
    /// (CONTRACT §19.3).
    private var forcesRightToLeft = false

    // Left and right, not leading and trailing: the padding (`UIEdgeInsets`) and the safe area are
    // absolute, so they stay on their sides in a right-to-left layout (CONTRACT §18.7).
    private var stackTop: NSLayoutConstraint!
    private var stackLeft: NSLayoutConstraint!
    private var stackRight: NSLayoutConstraint!
    private var stackBottom: NSLayoutConstraint!
    private var footerLeft: NSLayoutConstraint!
    private var footerRight: NSLayoutConstraint!
    private var footerTop: NSLayoutConstraint!
    private var footerBottom: NSLayoutConstraint!
    private var minimumHeight: NSLayoutConstraint!
    private var fillHeight: NSLayoutConstraint!

    // MARK: - Metrics (CONTRACT §16.14; the gaps of the content are in PaymentViewLayout)

    /// The least space above the footer.
    static let footerSpacing: CGFloat = 24
    /// Between two badges.
    static let badgeSpacing: CGFloat = 8
    /// Between the lock and its text.
    static let lockSpacing: CGFloat = 6
    /// The size of the secure line and the footer: 12 pt regular, scaled with Dynamic Type.
    static let secondaryFontSize: CGFloat = 12

    /// Creates the payment view for an order your server created.
    ///
    /// - Parameters:
    ///   - orderId: The order's id.
    ///   - clientSecret: The order's client secret (`pr_cs_…`).
    ///   - language: The language of the view, or `nil` for the configured or device language.
    ///   - style: The look. Defaults to the card part of Payriff's hosted payment page.
    ///   - strings: Your texts; see ``strings``. Defaults to none: the built-in texts.
    ///   - onResult: Called with each payment's result, and once with a fatal error; see
    ///     ``onResult``.
    public init(
        orderId: String,
        clientSecret: String,
        language: PayriffLanguage? = nil,
        style: PayriffPaymentViewStyle = PayriffPaymentViewStyle(),
        strings: PayriffStrings = PayriffStrings(),
        onResult: (@MainActor (PayriffResult) -> Void)? = nil
    ) {
        self.orderId = orderId
        self.clientSecret = clientSecret
        self.language = language
        self.style = style
        self.strings = strings
        self.onResult = onResult
        form = PayriffCardForm(showsHolder: true, language: language, style: style.formStyle)
        state = PaymentViewState(strings: CardStrings(language: language ?? .en))
        super.init(frame: .zero)
        // The Pay button shows the progress; the form is only locked.
        form.showsProcessingOverlay = false
        form.viewStrings = strings
        buildViews()
        applyStyle()
        if #available(iOS 17.0, *) {
            // The text size scales the fonts; the appearance picks the footer's logo.
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (view: PayriffPaymentView, _: UITraitCollection) in
                view.applyTexts()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Layout

    private func buildViews() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        // The view pads the safe area and the keyboard itself (updateInsets).
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.keyboardDismissMode = .interactive
        addSubview(scrollView)
        contentView.translatesAutoresizingMaskIntoConstraints = false
        // Its subviews change size with the content, so its layout catches every new height.
        contentView.onLayout = { [weak self] in self?.reportFittingHeightIfChanged() }
        scrollView.addSubview(contentView)

        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.adjustsFontForContentSizeCategory = true
        errorLabel.isHidden = true

        badgesRow.axis = .horizontal
        badgesRow.alignment = .center
        badgesRow.spacing = Self.badgeSpacing
        badgesRow.translatesAutoresizingMaskIntoConstraints = false
        badgeViews = PaymentViewAsset.badges.map(PaymentViewBadgeView.init(asset:))
        for badge in badgeViews { badgesRow.addArrangedSubview(badge) }
        badgesView.addSubview(badgesRow)

        secureLabel.numberOfLines = 0
        secureLabel.textAlignment = .center
        secureLabel.adjustsFontForContentSizeCategory = true
        let secureRow = UIStackView(arrangedSubviews: [lockView, secureLabel])
        secureRow.axis = .horizontal
        secureRow.alignment = .center
        secureRow.spacing = Self.lockSpacing
        secureRow.translatesAutoresizingMaskIntoConstraints = false
        secureView.addSubview(secureRow)

        // Hidden until Apple Pay is offered: without it the layout is that of CONTRACT §16.14.
        applePayButton.isHidden = true
        walletDivider.isHidden = true

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        for part in PaymentViewLayout.order(style.walletPlacement) {
            contentStack.addArrangedSubview(partView(part))
        }
        contentView.addSubview(contentStack)

        // CONTRACT §20.2: without a height of its style, the Apple Pay button is exactly as tall as
        // Pay as laid out, and at least 40. The lower bounds hold against every squeeze of the
        // content (the fitting size, a content taller than the view); they are 999, so that should
        // they meet the stack view's hiding constraint for a moment, they give way without a log.
        // The equality is weaker than Pay's own compact height (fittingSizeLevel), so a Pay lower
        // than 40 keeps its height, and stronger than the footer's placement (1), so the button
        // takes no spare room.
        let atLeastPay = applePayButton.heightAnchor.constraint(greaterThanOrEqualTo: payButton.heightAnchor)
        let atLeastMinimum = applePayButton.heightAnchor.constraint(greaterThanOrEqualToConstant: PayriffApplePayButtonStyle.minimumHeight)
        for bound in [atLeastPay, atLeastMinimum] {
            bound.priority = .required - 1
        }
        let asTallAsPay = applePayButton.heightAnchor.constraint(equalTo: payButton.heightAnchor)
        asTallAsPay.priority = UILayoutPriority(25)
        walletHeightConstraints = [asTallAsPay, atLeastPay, atLeastMinimum]

        poweredByLabel.numberOfLines = 0
        poweredByLabel.textAlignment = .center
        poweredByLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(poweredByLabel)

        payButton.addAction(UIAction { [weak self] _ in self?.pay() }, for: .touchUpInside)
        applePayButton.onTap = { [weak self] in self?.payWithApplePay() }
        form.onChange = { [weak self] _ in self?.formDidChange() }

        let frame = scrollView.frameLayoutGuide
        let content = scrollView.contentLayoutGuide
        stackTop = contentStack.topAnchor.constraint(equalTo: contentView.topAnchor)
        stackLeft = contentStack.leftAnchor.constraint(equalTo: contentView.leftAnchor)
        stackRight = contentView.rightAnchor.constraint(equalTo: contentStack.rightAnchor)
        stackBottom = contentView.bottomAnchor.constraint(greaterThanOrEqualTo: contentStack.bottomAnchor)
        footerLeft = poweredByLabel.leftAnchor.constraint(equalTo: contentView.leftAnchor)
        footerRight = contentView.rightAnchor.constraint(equalTo: poweredByLabel.rightAnchor)
        // The footer goes to the bottom when there is room, else 24 below the content.
        footerTop = poweredByLabel.topAnchor.constraint(greaterThanOrEqualTo: contentStack.bottomAnchor, constant: Self.footerSpacing)
        footerBottom = contentView.bottomAnchor.constraint(equalTo: poweredByLabel.bottomAnchor)
        // Places the footer while it is hidden. The weakest constraint of the view: with room to
        // spare, the gap goes above the footer and no part grows (the Pay button's own compact
        // height has priority fittingSizeLevel).
        let footerPlacement = poweredByLabel.topAnchor.constraint(equalTo: contentStack.bottomAnchor, constant: Self.footerSpacing)
        footerPlacement.priority = UILayoutPriority(1)
        // At least as tall as what the keyboard leaves visible, and no taller than its content needs.
        minimumHeight = contentView.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor)
        fillHeight = contentView.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fillHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            contentView.topAnchor.constraint(equalTo: content.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: frame.widthAnchor),
            minimumHeight,
            fillHeight,
            stackTop,
            stackLeft,
            stackRight,
            stackBottom,
            footerLeft,
            footerRight,
            footerPlacement,
            badgesRow.topAnchor.constraint(equalTo: badgesView.topAnchor),
            badgesRow.bottomAnchor.constraint(equalTo: badgesView.bottomAnchor),
            badgesRow.centerXAnchor.constraint(equalTo: badgesView.centerXAnchor),
            badgesRow.leadingAnchor.constraint(greaterThanOrEqualTo: badgesView.leadingAnchor),
            secureRow.topAnchor.constraint(equalTo: secureView.topAnchor),
            secureRow.bottomAnchor.constraint(equalTo: secureView.bottomAnchor),
            secureRow.centerXAnchor.constraint(equalTo: secureView.centerXAnchor),
            secureRow.leadingAnchor.constraint(greaterThanOrEqualTo: secureView.leadingAnchor),
        ])
        for label in [errorLabel, secureLabel, poweredByLabel] {
            label.setContentHuggingPriority(.required, for: .vertical)
        }
    }

    /// The view of a part of the content.
    func partView(_ part: PaymentViewLayout.Part) -> UIView {
        switch part {
        case .walletButton: return applePayButton
        case .walletDivider: return walletDivider
        case .form: return form
        case .payButton: return payButton
        case .error: return errorLabel
        case .badges: return badgesView
        case .secureNote: return secureView
        }
    }

    /// Arranges the parts in the order of the style's wallet placement, and sets the gaps between
    /// the parts that show, as ``PaymentViewLayout/content(walletPlacement:showWalletDivider:showBadges:showSecureNote:showsWallet:showsError:)``
    /// lists them (CONTRACT §16.14, §17.9, §20.1): 24 between the form and Pay, 8 to the error
    /// line, 24 to the badges, 20 from the badges to the secure line (24 without badges); with
    /// Apple Pay above the form, 16 under its button and under the divider; with Apple Pay under
    /// Pay, 12 between Pay and its button.
    private func updateSpacing() {
        let order = PaymentViewLayout.order(style.walletPlacement).map { partView($0) }
        if contentStack.arrangedSubviews != order {
            // Another placement: the parts move with their state, and the form keeps its focus.
            for (index, part) in order.enumerated() {
                contentStack.insertArrangedSubview(part, at: index)
            }
        }
        let content = PaymentViewLayout.content(
            walletPlacement: style.walletPlacement,
            showWalletDivider: style.showWalletDivider,
            showBadges: style.showBadges,
            showSecureNote: style.showSecureNote,
            showsWallet: !applePayButton.isHidden,
            showsError: !errorLabel.isHidden
        )
        for (above, below) in zip(content, content.dropFirst()) {
            contentStack.setCustomSpacing(below.gapAbove, after: partView(above.part))
        }
    }

    /// The Apple Pay button's height (CONTRACT §20.2,
    /// ``PaymentViewLayout/walletHeight(styleHeight:payButtonHeight:)``): with a height of its
    /// style, that height, at least 40; without one, exactly the Pay button's height as laid out,
    /// in the same layout pass and at least 40, also when Pay grows with Dynamic Type or shows its
    /// spinner. The constraints to Pay are active only while the button shows, so they never meet
    /// the stack view's hiding constraint, and a hidden button never pulls at Pay.
    private func updateWalletHeight() {
        let followsPay = style.applePayButton.height == nil
        applePayButton.hasIntrinsicHeight = !followsPay
        let active = followsPay && !applePayButton.isHidden
        guard walletHeightConstraints.contains(where: { $0.isActive != active }) else { return }
        if active {
            NSLayoutConstraint.activate(walletHeightConstraints)
        } else {
            NSLayoutConstraint.deactivate(walletHeightConstraints)
        }
    }

    /// The padding of the style, plus the safe area and the part of the keyboard that covers the
    /// view: the keyboard hides the bottom safe area, so it is not added twice.
    private func updateInsets() {
        let safe = safeAreaInsets
        let padding = style.padding
        let bottom = padding.bottom + max(0, safe.bottom - keyboardOverlap)
        stackTop.constant = padding.top + safe.top
        stackLeft.constant = padding.left + safe.left
        stackRight.constant = padding.right + safe.right
        stackBottom.constant = bottom
        footerLeft.constant = padding.left + safe.left
        footerRight.constant = padding.right + safe.right
        footerBottom.constant = bottom
        minimumHeight.constant = -keyboardOverlap
        fillHeight.constant = -keyboardOverlap
        scrollView.contentInset.bottom = keyboardOverlap
        scrollView.verticalScrollIndicatorInsets = UIEdgeInsets(top: safe.top, left: 0, bottom: max(safe.bottom, keyboardOverlap), right: 0)
    }

    override public func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateInsets()
    }

    override public func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // iOS 17 and later use the trait registration of init.
        if #available(iOS 17.0, *) { return }
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
            || previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyTexts()
        }
    }

    // MARK: - Style and texts

    private func applyStyle() {
        backgroundColor = style.backgroundColor
        let smoothing = CornerSmoothing.clamped(style.cornerSmoothing)
        form.paymentViewLook = PaymentViewFormLook(cornerSmoothing: smoothing, badgeBorderColor: style.badgeBorderColor)
        form.style = style.formStyle
        payButton.apply(style)
        for badge in badgeViews {
            badge.apply(borderColor: style.badgeBorderColor ?? PayriffPaymentViewStyle.Defaults.badgeBorder, cornerSmoothing: smoothing)
        }
        errorLabel.font = CardFormSectionView.scaledFont(style.formStyle.errorTextStyle.font, relativeTo: .footnote)
        errorLabel.textColor = style.formStyle.errorTextStyle.color ?? style.formStyle.errorColor
        secureLabel.font = Self.secondaryFont
        secureLabel.textColor = style.secondaryTextColor
        badgesView.isHidden = !style.showBadges
        secureView.isHidden = !style.showSecureNote
        poweredByLabel.isHidden = !style.showPoweredBy
        applePayButton.apply(style.applePayButton, defaultHeight: style.buttonHeight, defaultCornerRadius: style.buttonCornerRadius)
        walletDivider.apply(font: Self.secondaryFont, textColor: style.secondaryTextColor, lineColor: style.formStyle.borderColor)
        walletDivider.isHidden = !showsWalletDivider
        footerTop.isActive = style.showPoweredBy
        footerBottom.isActive = style.showPoweredBy
        state.payButtonLabel = style.payButtonLabel
        state.payButtonTitle = style.payButtonTitle
        updateSpacing()
        updateWalletHeight()
        updateInsets()
        applyTexts()
    }

    /// 12 pt regular, scaled with Dynamic Type like captions.
    private static var secondaryFont: UIFont {
        CardFormSectionView.scaledFont(.systemFont(ofSize: secondaryFontSize), relativeTo: .caption1)
    }

    /// The texts in the effective language, with your texts (or the style's): the Pay title, the
    /// secure line and the footer. Arabic makes the view right to left (CONTRACT §19.3).
    private func applyTexts() {
        let language = form.effectiveLanguage
        state.strings = CardStrings(language: language, overrides: form.effectiveStrings)
        if language.isRightToLeft || forcesRightToLeft {
            forcesRightToLeft = language.isRightToLeft
            applyLayoutDirection(forcesRightToLeft ? .forceRightToLeft : .unspecified)
            setNeedsLayout()
        }
        secureLabel.text = PaymentViewState.nonBlank(style.secureNoteText) ?? state.strings.view(.secure)
        walletDivider.text = PaymentViewState.nonBlank(style.walletDividerText) ?? state.strings.view(.orPayByCard)
        poweredByLabel.attributedText = poweredByText()
        poweredByLabel.accessibilityLabel = state.strings.view(.poweredBy)
        render()
    }

    /// `view.poweredBy` with the Payriff logo (82×16) where the first "Payriff" is, centred on the
    /// text: "Powered by [logo]", "[logo] tərəfindən hazırlanıb"; a text of yours without
    /// "Payriff" is followed by a space and the logo (CONTRACT §18.6). The logo follows the view's
    /// appearance: `payriff-logo`, or `payriff-logo-dark` in dark mode (CONTRACT §16.14).
    func poweredByText() -> NSAttributedString {
        let font = Self.secondaryFont
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: style.secondaryTextColor,
            .paragraphStyle: centred,
        ]
        let strings = state.strings
        let asset = PaymentViewAsset.logo(dark: traitCollection.userInterfaceStyle == .dark)
        guard let logo = asset.image else {
            return NSAttributedString(string: strings.view(.poweredBy), attributes: attributes)
        }
        let parts = strings.footerParts
        let size = asset.size
        let attachment = NSTextAttachment()
        attachment.image = logo
        attachment.bounds = CGRect(x: 0, y: ((font.capHeight - size.height) / 2).rounded(), width: size.width, height: size.height)
        let text = NSMutableAttributedString(string: parts.before, attributes: attributes)
        let logoText = NSMutableAttributedString(attachment: attachment)
        logoText.addAttributes(attributes, range: NSRange(location: 0, length: logoText.length))
        text.append(logoText)
        text.append(NSAttributedString(string: parts.after, attributes: attributes))
        return text
    }

    // MARK: - Fitting height

    /// The height the view needs at `width` to show all of its content without scrolling: the
    /// padding, the Apple Pay button and its divider while they show, the card form, the Pay
    /// button, the error line while it shows, the badges, the secure line and the footer. The safe
    /// area and the keyboard are not counted: the view adds them to its padding when they cover it.
    ///
    /// A sheet's custom detent is a height within the sheet's safe area, so this value makes a
    /// sheet as tall as the view. With the keyboard up the view still scrolls.
    ///
    /// ```swift
    /// let payment = UIViewController()
    /// payment.view = paymentView
    /// if let sheet = payment.sheetPresentationController {
    ///     sheet.detents = [.custom { [weak self, weak paymentView] context in
    ///         guard let width = self?.view.bounds.width, let paymentView else { return nil }
    ///         return min(paymentView.fittingHeight(forWidth: width), context.maximumDetentValue)
    ///     }]
    ///     paymentView.onFittingHeightChange = { [weak sheet] _ in
    ///         sheet?.animateChanges { sheet?.invalidateDetents() }
    ///     }
    /// }
    /// present(payment, animated: true)
    /// ```
    ///
    /// - Parameter width: The width the view has or will have; for a sheet on iPhone, the
    ///   screen's width.
    /// - Returns: The height in points, rounded up to a whole point.
    public func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        let padding = style.padding
        let contentWidth = max(0, width - padding.left - padding.right - safeAreaInsets.left - safeAreaInsets.right)
        var height = padding.top + padding.bottom
        height += contentStack.systemLayoutSizeFitting(
            CGSize(width: contentWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        if style.showPoweredBy {
            height += Self.footerSpacing + poweredByLabel.sizeThatFits(CGSize(width: contentWidth, height: .greatestFiniteMagnitude)).height
        }
        return Self.wholePoints(height)
    }

    /// ``fittingHeight(forWidth:)`` at the view's width, read from its layout: the parts keep their
    /// own heights, and only the gap above the footer grows with the view.
    var laidOutFittingHeight: CGFloat {
        let padding = style.padding
        var height = padding.top + contentStack.bounds.height + padding.bottom
        if style.showPoweredBy {
            height += Self.footerSpacing + poweredByLabel.bounds.height
        }
        return Self.wholePoints(height)
    }

    /// `height` rounded up to a whole point, so the content fits in it; a rounding error of the
    /// layout does not add a point.
    private static func wholePoints(_ height: CGFloat) -> CGFloat {
        (height - 0.01).rounded(.up)
    }

    /// Passes the fitting height to ``onFittingHeightChange`` when it changed. Runs after every
    /// layout of the content, which follows every change of its height.
    private func reportFittingHeightIfChanged() {
        guard let onFittingHeightChange, bounds.width > 0 else { return }
        let height = laidOutFittingHeight
        guard height != reportedFittingHeight else { return }
        reportedFittingHeight = height
        onFittingHeightChange(height)
    }

    // MARK: - State

    /// Shows the state: the Apple Pay button and its divider, the Pay button's title, whether it
    /// is enabled or busy, and the error line.
    private func render() {
        state.isFormComplete = form.isComplete
        payButton.title = state.payTitle
        payButton.isBusy = state.isPaying || form.isProcessing
        payButton.isEnabled = state.isPayEnabled && !form.isProcessing
        // CONTRACT §17.9: disabled at 50% opacity while any payment runs, card or wallet.
        // CONTRACT §20.3: disabled at 50% too until the order is applied.
        applePayButton.isEnabled = state.isApplePayEnabled && !form.isProcessing
        let showsApplePay = state.isApplePayShown
        if applePayButton.isHidden == showsApplePay || walletDivider.isHidden == showsWalletDivider {
            // CONTRACT §20.3: shown as soon as the device can pay, before the order arrives, in its
            // place and without animation; the order enables it or hides it.
            applePayButton.isHidden = !showsApplePay
            walletDivider.isHidden = !showsWalletDivider
            updateSpacing()
            updateWalletHeight()
        }
        let message = state.errorMessage
        guard errorLabel.text != message || errorLabel.isHidden != (message == nil) else { return }
        errorLabel.text = message
        errorLabel.isHidden = message == nil
        updateSpacing()
        if let message, window != nil {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    /// Whether the divider shows: with the Apple Pay button above the form, unless the style hides
    /// it (CONTRACT §17.9, §20.1).
    private var showsWalletDivider: Bool {
        PaymentViewLayout.showsWalletDivider(
            walletPlacement: style.walletPlacement,
            showWalletDivider: style.showWalletDivider,
            showsWallet: state.isApplePayShown
        )
    }

    private func formDidChange() {
        render()
        scrollToFocusedSection(animated: true)
    }

    // MARK: - Order (CONTRACT §16.14: read when the view appears)

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        keyboardObservers.forEach { NotificationCenter.default.removeObserver($0) }
        keyboardObservers.removeAll()
        if keyboardOverlap != 0 {
            keyboardOverlap = 0
            updateInsets()
        }
        guard window != nil else { return }
        // The configured language may have changed since the view was made.
        applyTexts()
        observeKeyboard()
        appear()
    }

    /// The view appeared: the device is checked (CONTRACT §16.16), then the order is read unless
    /// it is loaded, loading, or failed for good; with Apple Pay, the device check runs first
    /// (``loadOrder()``).
    func appear() {
        guard deviceMayPay() else { return }
        loadOrderIfNeeded()
    }

    /// Whether card payments may run on this device. Otherwise the view says so, keeps Pay
    /// disabled, does not read the order and reports `DEVICE_COMPROMISED` once; it stays so for
    /// this order.
    private func deviceMayPay() -> Bool {
        guard state.deviceRefusal == nil else { return false }
        let allowsCompromisedDevices = Payriff.configuration?.allowCompromisedDevices ?? false
        guard let refusal = Payriff.deviceIntegrityError(allowCompromisedDevices: allowsCompromisedDevices) else { return true }
        // A late answer for the order is dropped.
        loadGeneration += 1
        loadTask = nil
        let report = state.deviceWasRefused(refusal)
        render()
        // CONTRACT §18.5: the view gets no order.
        onLoadFailed?(refusal)
        if let report { onResult?(report) }
        return false
    }

    /// Reads the order unless it is loaded, loading, or failed for good (a fatal error).
    func loadOrderIfNeeded() {
        guard loadTask == nil, state.needsOrder else { return }
        loadOrder()
    }

    /// Reads the order. With a valid Apple Pay configuration the device check runs first, at once
    /// (CONTRACT §20.3): on a yes the Apple Pay button shows now, disabled until the order arrives.
    /// An order that asks for device attestation warms App Attest up in the background (CONTRACT
    /// §21.2).
    private func loadOrder() {
        loadGeneration += 1
        let generation = loadGeneration
        state.orderWillLoad()
        orderAttestation = nil
        state.deviceCanPayWithApplePay = Payriff.applePayDeviceCheck()
        render()
        let orderId = orderId
        let clientSecret = clientSecret
        loadTask = Task { [weak self] in
            let result: Result<ClientAPIClient.OrderRead, PayriffError>
            do throws(PayriffError) {
                result = .success(try await Payriff.readOrder(orderId: orderId, clientSecret: clientSecret, preparingAttestation: true))
            } catch {
                result = .failure(error)
            }
            self?.orderDidLoad(result, generation: generation)
        }
    }

    private func orderDidLoad(_ read: Result<ClientAPIClient.OrderRead, PayriffError>, generation: Int) {
        guard generation == loadGeneration else { return }
        loadTask = nil
        let result = read.map(\.order)
        orderAttestation = try? read.get().attestation
        let fatal = state.orderDidLoad(result)
        if case .success(let order) = result { decideApplePay(for: order) }
        render()
        // CONTRACT §18.5: every answer of the order, then a fatal error once.
        switch result {
        case .success(let order): onOrderLoaded?(order)
        case .failure(let error): onLoadFailed?(error)
        }
        if let fatal { onResult?(fatal) }
    }

    /// Decides whether Apple Pay is offered for the order (CONTRACT §17.3), with the device check's
    /// answer from when the order load started; the device passed its integrity check then too.
    /// An offer enables the button; otherwise it hides. The decision is logged once per order.
    private func decideApplePay(for order: PayriffClientOrder) {
        let offer = Payriff.applePayOffer(for: order, deviceAnswer: state.deviceCanPayWithApplePay)
        if loggedApplePayOrderId != order.orderId {
            loggedApplePayOrderId = order.orderId
            Log.debug(offer.logLine)
        }
        state.applePayRequest = offer.request
    }

    /// Pays another order: the view forgets the previous one, checks the device again and reads
    /// the new one when it is on screen. ``PayriffPaymentScreen`` calls it when its order changes.
    func setOrder(orderId: String, clientSecret: String) {
        guard orderId != self.orderId || clientSecret != self.clientSecret else { return }
        self.orderId = orderId
        self.clientSecret = clientSecret
        // A late answer for the previous order is dropped.
        loadGeneration += 1
        loadTask = nil
        state.orderDidChange()
        orderAttestation = nil
        render()
        if window != nil { appear() }
    }

    // MARK: - Pay

    /// Pay: ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)`` with the view's form.
    func pay() {
        render()
        guard state.isPayEnabled, !form.isProcessing else { return }
        state.paymentWillStart()
        render()
        // CONTRACT §18.5: the attempt starts; nothing is sent yet.
        onPaymentStarted?(.card)
        // The view stays alive until the result is delivered.
        Payriff.confirmCardPayment(form, orderId: orderId, clientSecret: clientSecret, from: presenter) { result in
            self.paymentDidFinish(result)
        }
    }

    private func paymentDidFinish(_ result: PayriffResult) {
        state.paymentDidFinish(result)
        render()
        onResult?(result)
    }

    // MARK: - Apple Pay (CONTRACT §17.6, §17.9)

    /// The Apple Pay button: the Apple Pay sheet for the order, then the payment of its token. The
    /// form is locked and Pay shows its spinner meanwhile.
    func payWithApplePay() {
        render()
        guard state.isApplePayEnabled, !form.isProcessing, let request = state.applePayRequest else { return }
        state.paymentWillStart()
        form.setProcessing(true)
        render()
        // CONTRACT §18.5: the attempt starts before the Apple Pay sheet opens.
        onPaymentStarted?(.applePay)
        // The view stays alive until the outcome is delivered.
        Payriff.startApplePayPayment(
            request,
            orderId: orderId,
            clientSecret: clientSecret,
            attestation: orderAttestation,
            anchor: self,
            presenter: presenter,
            language: form.effectiveLanguage,
            strings: form.effectiveStrings
        ) { outcome in
            self.applePayDidFinish(outcome)
        }
    }

    private func applePayDidFinish(_ outcome: ApplePayPayment.Outcome) {
        switch outcome {
        case .closed:
            // CONTRACT §17.8: nothing is reported; the customer can try again or pay by card.
            form.setProcessing(false)
            state.paymentWasClosed()
            render()
        case .finished(let result):
            // The form unlocks; its values are cleared after a final result, as after a card's.
            form.paymentDidFinish(result)
            paymentDidFinish(result)
        }
    }

    // MARK: - Keyboard

    private func observeKeyboard() {
        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
            keyboardObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let info = notification.userInfo
                let hides = notification.name == UIResponder.keyboardWillHideNotification
                let frame = hides ? nil : (info?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
                let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
                let curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 7
                MainActor.assumeIsolated {
                    self?.keyboardWillChange(to: frame, duration: duration, curve: curve)
                }
            })
        }
    }

    /// The keyboard moves to `screenFrame` (`nil`: it hides): make room for it and keep the field
    /// being edited visible.
    func keyboardWillChange(to screenFrame: CGRect?, duration: TimeInterval = 0, curve: UInt = 7) {
        let overlap = keyboardOverlap(at: screenFrame)
        guard overlap != keyboardOverlap else { return }
        keyboardOverlap = overlap
        let options = UIView.AnimationOptions(rawValue: curve << 16).union(.beginFromCurrentState)
        UIView.animate(withDuration: duration, delay: 0, options: options) {
            self.updateInsets()
            self.layoutIfNeeded()
            self.scrollToFocusedSection(animated: false)
        }
    }

    /// How much of the view, from its bottom, a keyboard at `screenFrame` covers.
    private func keyboardOverlap(at screenFrame: CGRect?) -> CGFloat {
        guard let screenFrame, !screenFrame.isEmpty, let window else { return 0 }
        let frame = convert(screenFrame, from: window.screen.coordinateSpace)
        let covered = bounds.intersection(frame)
        guard !covered.isNull, !covered.isEmpty else { return 0 }
        return max(0, bounds.maxY - covered.minY)
    }

    /// Scrolls the section being edited (its box and error line) above the keyboard.
    private func scrollToFocusedSection(animated: Bool) {
        guard keyboardOverlap > 0, let section = form.focusedSectionView else { return }
        layoutIfNeeded()
        let rect = section.convert(section.bounds, to: scrollView).insetBy(dx: 0, dy: -12)
        let current = scrollView.contentOffset.y
        let visibleTop = current + safeAreaInsets.top
        let visibleBottom = current + scrollView.bounds.height - keyboardOverlap
        var offset = current
        if rect.maxY > visibleBottom { offset += rect.maxY - visibleBottom }
        if rect.minY < visibleTop + (offset - current) { offset = rect.minY - safeAreaInsets.top }
        let maximum = max(0, scrollView.contentSize.height + scrollView.contentInset.bottom - scrollView.bounds.height)
        offset = min(max(0, offset), maximum)
        guard abs(offset - current) > 0.5 else { return }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: animated)
    }
}

/// The scrolling content of ``PayriffPaymentView``; tells the view after every layout, so the view
/// sees each new height of its parts.
@MainActor
final class PaymentViewContentView: UIView {
    var onLayout: (@MainActor () -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// The Pay button of ``PayriffPaymentView`` (CONTRACT §16.14, §18.2, §18.3): the brand colour, a
/// white title, 50% opacity while disabled (or the style's disabled colours at full opacity), a
/// spinner in place of the title while a payment runs, and the style's corner smoothing.
@MainActor
final class PaymentViewPayButton: UIControl {
    let titleLabel = UILabel()
    let spinner = UIActivityIndicatorView(style: .medium)
    private var minimumHeight: NSLayoutConstraint!
    /// The colours of the enabled and the disabled button.
    private var colors = Colors(
        fill: PayriffPaymentViewStyle.Defaults.button,
        text: PayriffPaymentViewStyle.Defaults.buttonText,
        disabledFill: nil,
        disabledText: nil
    )

    /// The button's shape (internal for tests); continuous corners without smoothing, as in rc.3.
    private(set) lazy var shape = SmoothedShape(view: self, defaultCornerCurve: .continuous)

    /// The style's colours of the button.
    private struct Colors {
        var fill: UIColor
        var text: UIColor
        var disabledFill: UIColor?
        var disabledText: UIColor?

        /// Whether a disabled button has colours of its own, at full opacity (CONTRACT §18.3).
        var hasDisabledColors: Bool { disabledFill != nil || disabledText != nil }
    }

    /// The space between the title and the button's edges.
    static let titleInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)

    /// The title, also the VoiceOver label.
    var title = "" {
        didSet {
            titleLabel.text = title
            accessibilityLabel = title
        }
    }

    /// Whether a payment runs: a spinner replaces the title.
    var isBusy = false {
        didSet { if isBusy != oldValue { update() } }
    }

    override var isEnabled: Bool {
        didSet { update() }
    }

    override var isHighlighted: Bool {
        didSet { update() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.adjustsFontForContentSizeCategory = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        addSubview(titleLabel)
        addSubview(spinner)
        minimumHeight = heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        // No taller than the title needs, and at least `buttonHeight`.
        let compact = heightAnchor.constraint(equalToConstant: 0)
        compact.priority = .fittingSizeLevel
        let insets = Self.titleInsets
        NSLayoutConstraint.activate([
            minimumHeight,
            compact,
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: insets.left),
            titleLabel.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: insets.top),
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func apply(_ style: PayriffPaymentViewStyle) {
        colors = Colors(
            fill: style.buttonColor,
            text: style.buttonTextStyle.color ?? PayriffPaymentViewStyle.Defaults.buttonText,
            disabledFill: style.buttonDisabledColor,
            disabledText: style.buttonDisabledTextColor
        )
        shape.update(cornerRadius: style.buttonCornerRadius, smoothing: style.cornerSmoothing)
        minimumHeight.constant = style.buttonHeight
        titleLabel.font = CardFormSectionView.scaledFont(style.buttonTextStyle.font, relativeTo: .body)
        update()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.layout()
    }

    /// Whether a tap pays: enabled and not busy.
    var isActive: Bool { isEnabled && !isBusy }

    /// Whether the button shows the style's disabled colours at full opacity now.
    var showsDisabledColors: Bool { !isActive && colors.hasDisabledColors }

    private func update() {
        let fill: UIColor
        let text: UIColor
        if showsDisabledColors {
            fill = colors.disabledFill ?? colors.fill
            text = colors.disabledText ?? colors.text
            alpha = 1
        } else {
            fill = colors.fill
            text = colors.text
            alpha = isActive ? (isHighlighted ? 0.8 : 1) : 0.5
        }
        backgroundColor = fill
        titleLabel.textColor = text
        spinner.color = text
        titleLabel.isHidden = isBusy
        if isBusy {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        accessibilityTraits = isActive ? .button : [.button, .notEnabled]
    }
}

/// A badge of the badge row of ``PayriffPaymentView`` (CONTRACT §18.4): the brand's frameless mark
/// (``PaymentViewAsset``) at the asset's size, in a 1-point frame with 4-point outer corners and a
/// transparent fill that is drawn in code, in the style's badge border colour and corner
/// smoothing. VoiceOver reads the brand's name.
@MainActor
final class PaymentViewBadgeView: UIView {
    let asset: PaymentViewAsset
    let imageView: UIImageView

    /// The frame's outer corner radius and width.
    static let cornerRadius: CGFloat = 4
    static let borderWidth: CGFloat = 1

    /// The frame (internal for tests); circular corners without smoothing, as the framed images had.
    private(set) lazy var shape = SmoothedShape(view: self)

    init(asset: PaymentViewAsset) {
        self.asset = asset
        imageView = UIImageView(image: asset.image)
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isAccessibilityElement = false
        addSubview(imageView)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: asset.size.width),
            heightAnchor.constraint(equalToConstant: asset.size.height),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        isAccessibilityElement = asset.accessibilityLabel != nil
        accessibilityLabel = asset.accessibilityLabel
        accessibilityTraits = .image
        apply(borderColor: PayriffPaymentViewStyle.Defaults.badgeBorder, cornerSmoothing: 0)
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (badge: PaymentViewBadgeView, _: UITraitCollection) in
                badge.shape.resolveColors()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The frame's colour and corner smoothing.
    func apply(borderColor: UIColor, cornerSmoothing: CGFloat) {
        shape.borderColor = borderColor
        shape.update(cornerRadius: Self.cornerRadius, smoothing: cornerSmoothing, borderWidth: Self.borderWidth)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // UIKit lays views out again when the appearance changes.
        shape.layout()
    }
}

/// The lock before the secure line of ``PayriffPaymentView`` (CONTRACT §16.14), drawn in code
/// (``PaymentViewLock``): 15×15 points in `#56BE3D`. It is decoration, so VoiceOver skips it.
@MainActor
final class PaymentViewLockView: UIView {
    /// The shackle and the body, stroked.
    let outlineLayer = CAShapeLayer()
    /// The keyhole, filled.
    let keyholeLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        let color = UIColor(rgb: PaymentViewLock.color).cgColor
        let square = CGRect(x: 0, y: 0, width: PaymentViewLock.side, height: PaymentViewLock.side)
        outlineLayer.frame = square
        outlineLayer.path = PaymentViewLock.outline()
        outlineLayer.fillColor = nil
        outlineLayer.strokeColor = color
        outlineLayer.lineWidth = PaymentViewLock.lineWidth()
        outlineLayer.lineCap = .round
        outlineLayer.lineJoin = .round
        keyholeLayer.frame = square
        keyholeLayer.path = PaymentViewLock.keyhole()
        keyholeLayer.fillColor = color
        layer.addSublayer(outlineLayer)
        layer.addSublayer(keyholeLayer)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PaymentViewLock.side),
            heightAnchor.constraint(equalToConstant: PaymentViewLock.side),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
#endif
