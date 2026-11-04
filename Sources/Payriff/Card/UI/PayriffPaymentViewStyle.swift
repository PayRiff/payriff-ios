#if canImport(UIKit)
import UIKit

/// The look of ``PayriffPaymentView`` and ``PayriffPaymentScreen`` (CONTRACT §16.14, §17.9).
///
/// Every property has a default, and the defaults reproduce the card part of Payriff's hosted
/// payment page (pay.payriff.com) in the system font, in light and dark mode. Change only what you
/// need:
///
/// ```swift
/// var style = PayriffPaymentViewStyle()
/// style.buttonColor = .systemIndigo
/// style.buttonCornerRadius = 8
/// style.payButtonLabel = "Pay now"   // "Pay now 1.02 AZN"
/// style.cornerSmoothing = 0.6        // iOS-like corners everywhere
/// style.showPoweredBy = false
/// style.formStyle.cornerRadius = 8
///
/// let paymentView = PayriffPaymentView(orderId: orderId, clientSecret: clientSecret, style: style)
/// ```
///
/// Colours you set are used as they are; pass a dynamic `UIColor` (a system colour or
/// `UIColor(dynamicProvider:)`) to follow the appearance. Any font works, including Inter, which
/// the page uses; fonts scale with Dynamic Type.
public struct PayriffPaymentViewStyle: Sendable, Equatable {
    /// The background of the whole view. Defaults to `#FCFCFD`, and `#222224` in dark mode.
    public var backgroundColor: UIColor

    /// The space around the content. The view adds the safe area to it, and the part of the
    /// keyboard that covers the view. Defaults to 20 points on every side.
    public var padding: UIEdgeInsets

    /// The fill of the Pay button. Defaults to Payriff's brand colour `#4DBDC6`.
    public var buttonColor: UIColor

    /// The Pay button's title ("Pay 1.02 AZN"). Defaults to 16 pt semibold; a `nil` colour is
    /// white. The spinner shown while paying takes the same colour.
    public var buttonTextStyle: PayriffCardFormStyle.TextStyle

    /// The fill of the disabled Pay button (CONTRACT §18.3). Defaults to `nil`. With this or
    /// ``buttonDisabledTextColor`` set, a disabled Pay button is drawn at full opacity in these
    /// colours, ``buttonColor`` standing in for a `nil` one; with neither, it is the enabled button
    /// at 50% opacity. The button is disabled while the order loads or cannot be paid, while the
    /// form is incomplete and while paying.
    public var buttonDisabledColor: UIColor?

    /// The title and spinner colour of the disabled Pay button (CONTRACT §18.3). Defaults to `nil`:
    /// the enabled title's colour. See ``buttonDisabledColor``.
    public var buttonDisabledTextColor: UIColor?

    /// The height of the Pay button. Defaults to 44; the button grows with large Dynamic Type
    /// sizes, and the Apple Pay button follows it unless ``applePayButton`` has a height.
    public var buttonHeight: CGFloat

    /// The corner radius of the Pay button. Defaults to 16.
    public var buttonCornerRadius: CGFloat

    /// The corner smoothing of every rounded rectangle of the view, from 0 to 1, as Figma's corner
    /// smoothing (CONTRACT §18.2). 0, the default, keeps the default corners; above 0 the SDK
    /// draws the smoothed shape itself. Values outside 0…1 are clamped. It applies to the Pay
    /// button, the badges and the card form, unless ``PayriffCardFormStyle/cornerSmoothing`` of
    /// ``formStyle`` is set; not to the Apple Pay button.
    public var cornerSmoothing: CGFloat

    /// The whole text of the Pay button, in every state and language (CONTRACT §18.1): no amount
    /// or currency is added, also while the amount is unknown, and the spinner still replaces it
    /// while paying. Trimmed; blank counts as `nil`. It wins over ``payButtonLabel`` and
    /// ``PayriffStrings/pay``. Defaults to `nil`.
    ///
    /// The SDK then never shows the amount on the button, but the Apple Pay sheet and the bank's
    /// 3-D Secure page still show the order's real amount and currency: show the customer the
    /// amount they will be charged yourself.
    public var payButtonTitle: String?

    /// The word of the Pay button, in place of "Pay" in the view's language; it is shown as it is
    /// in every language. The amount and the currency still follow it ("Pay now 1.02 AZN"), and
    /// it shows alone while the amount is unknown. Defaults to `nil`: "Pay", "Ödə" or "Оплатить".
    public var payButtonLabel: String?

    /// The colour of the "Proceed securely by PCI DSS" line and the "Powered by Payriff" footer.
    /// Defaults to `#76787F`.
    public var secondaryTextColor: UIColor

    /// Whether to show the Mastercard and Visa badges under the Pay button. Defaults to `true`.
    public var showBadges: Bool

    /// The 1-point frames of the badges (CONTRACT §18.4). In this view it is also the border of the
    /// brand mark's badge in the number field, unless ``PayriffCardFormStyle/brandMarkBorderColor``
    /// of ``formStyle`` is set. Defaults to `nil`: `#ECEEF0` for the badges, `#D1D1D6` for the
    /// brand mark.
    public var badgeBorderColor: UIColor?

    /// Whether to show the lock and "Proceed securely by PCI DSS". Defaults to `true`.
    public var showSecureNote: Bool

    /// The text next to the lock, in place of "Proceed securely by PCI DSS" in the view's
    /// language; it is shown as it is in every language. Defaults to `nil`: the localized text.
    public var secureNoteText: String?

    /// Whether to show "Powered by" and the Payriff logo at the bottom. Defaults to `true`. In
    /// dark mode the logo's wordmark is light (`#E1E4E8`).
    public var showPoweredBy: Bool

    /// The card form inside the view (``PayriffCardForm/style``). Its error colour and error text
    /// style are also used for the view's error line under the Pay button. Set
    /// ``PayriffCardFormStyle/showLabels`` to `false` to hide "Card holder" and "Card
    /// information".
    public var formStyle: PayriffCardFormStyle

    /// The Apple Pay button, shown when Apple Pay is offered (``PayriffConfig/applePay``), above
    /// the card form or under Pay (``walletPlacement``): its type, theme, corner radius and height.
    /// A `nil` height makes it exactly as tall as the Pay button, also when Pay grows with Dynamic
    /// Type, and at least 40 (CONTRACT §20.2); a `nil` corner radius takes ``buttonCornerRadius``.
    /// Defaults to the plain button in the automatic theme.
    public var applePayButton: PayriffApplePayButtonStyle

    /// The text of the divider between the Apple Pay button and the card form, in place of "Or
    /// pay by card" in the view's language; it is shown as it is in every language. Trimmed; blank
    /// counts as `nil`. Defaults to `nil`: the localized text. No effect with ``walletPlacement``
    /// ``PayriffWalletPlacement/belowPayButton``.
    public var walletDividerText: String?

    /// Whether to show the divider under the Apple Pay button. Defaults to `true`. It shows only
    /// with the button, and never with ``walletPlacement``
    /// ``PayriffWalletPlacement/belowPayButton``.
    public var showWalletDivider: Bool

    /// Where the Apple Pay button shows (CONTRACT §20.1). Defaults to
    /// ``PayriffWalletPlacement/top``: above the card form, with the divider under it.
    /// ``PayriffWalletPlacement/belowPayButton`` puts it 12 points under the Pay button, without
    /// the divider. Without Apple Pay the view looks the same either way.
    public var walletPlacement: PayriffWalletPlacement

    /// Creates a style. Every argument defaults to the look of Payriff's hosted payment page.
    public init(
        backgroundColor: UIColor = Defaults.background,
        padding: UIEdgeInsets = UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20),
        buttonColor: UIColor = Defaults.button,
        buttonTextStyle: PayriffCardFormStyle.TextStyle = PayriffCardFormStyle.TextStyle(size: 16, weight: .semibold),
        buttonDisabledColor: UIColor? = nil,
        buttonDisabledTextColor: UIColor? = nil,
        buttonHeight: CGFloat = 44,
        buttonCornerRadius: CGFloat = 16,
        cornerSmoothing: CGFloat = 0,
        payButtonTitle: String? = nil,
        payButtonLabel: String? = nil,
        secondaryTextColor: UIColor = Defaults.secondaryText,
        showBadges: Bool = true,
        badgeBorderColor: UIColor? = nil,
        showSecureNote: Bool = true,
        secureNoteText: String? = nil,
        showPoweredBy: Bool = true,
        formStyle: PayriffCardFormStyle = PayriffCardFormStyle(),
        applePayButton: PayriffApplePayButtonStyle = PayriffApplePayButtonStyle(),
        walletDividerText: String? = nil,
        showWalletDivider: Bool = true,
        walletPlacement: PayriffWalletPlacement = .top
    ) {
        self.backgroundColor = backgroundColor
        self.padding = padding
        self.buttonColor = buttonColor
        self.buttonTextStyle = buttonTextStyle
        self.buttonDisabledColor = buttonDisabledColor
        self.buttonDisabledTextColor = buttonDisabledTextColor
        self.buttonHeight = buttonHeight
        self.buttonCornerRadius = buttonCornerRadius
        self.cornerSmoothing = cornerSmoothing
        self.payButtonTitle = payButtonTitle
        self.payButtonLabel = payButtonLabel
        self.secondaryTextColor = secondaryTextColor
        self.showBadges = showBadges
        self.badgeBorderColor = badgeBorderColor
        self.showSecureNote = showSecureNote
        self.secureNoteText = secureNoteText
        self.showPoweredBy = showPoweredBy
        self.formStyle = formStyle
        self.applePayButton = applePayButton
        self.walletDividerText = walletDividerText
        self.showWalletDivider = showWalletDivider
        self.walletPlacement = walletPlacement
    }

    /// The look of Payriff's hosted payment page; the same as `PayriffPaymentViewStyle()`.
    public static let `default` = PayriffPaymentViewStyle()

    /// The default colours of the payment page (CONTRACT §16.14), shared instances so that two
    /// default styles are equal.
    @usableFromInline
    enum Defaults {
        /// The page: `#FCFCFD`, dark `#222224`.
        @usableFromInline static let background = UIColor(light: 0xFCFCFD, dark: 0x222224)
        /// Payriff's brand colour, also the form's focus colour.
        @usableFromInline static let button = PayriffCardFormStyle.Defaults.focus
        /// The secure line and the footer.
        @usableFromInline static let secondaryText = UIColor(rgb: 0x76787F)
        /// The Pay button's title and spinner.
        static let buttonText = UIColor.white
        /// The frames of the badges: `#ECEEF0`, in light and dark mode, as the framed images had.
        static let badgeBorder = UIColor(rgb: 0xECEEF0)
    }
}
#endif
