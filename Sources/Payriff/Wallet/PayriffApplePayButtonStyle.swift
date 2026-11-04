import CoreGraphics
import Foundation
#if canImport(PassKit)
import PassKit
#endif

/// The look of the Apple Pay button (CONTRACT §17.10): in ``PayriffPaymentView``
/// (``PayriffPaymentViewStyle/applePayButton``) and in ``PayriffApplePayButton``.
///
/// The button is Apple's own `PKPaymentButton`: only Apple may draw the Apple Pay mark, so the type,
/// the theme, the corner radius and the height are all you can change.
///
/// ```swift
/// var style = PayriffPaymentViewStyle()
/// style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: 8)
/// ```
public struct PayriffApplePayButtonStyle: Sendable, Hashable {
    /// The words on the button. Defaults to ``PayriffApplePayButtonType/plain``, the Apple Pay mark
    /// alone.
    public var type: PayriffApplePayButtonType

    /// The colours of the button. Defaults to ``PayriffApplePayButtonTheme/automatic``: black in
    /// light mode, white in dark mode.
    public var theme: PayriffApplePayButtonTheme

    /// The corner radius. `nil`, the default, is the payment view's
    /// ``PayriffPaymentViewStyle/buttonCornerRadius`` (16) in ``PayriffPaymentView`` and 16 in
    /// ``PayriffApplePayButton``. A negative radius counts as 0.
    public var cornerRadius: CGFloat?

    /// The height. `nil`, the default, is exactly the Pay button's height in ``PayriffPaymentView``
    /// (``PayriffPaymentViewStyle/buttonHeight``, 44, and taller at large Dynamic Type sizes) and 44
    /// in ``PayriffApplePayButton``. A height below 40 is raised to 40.
    public var height: CGFloat?

    /// Creates a style. Every argument defaults to the plain, automatic button.
    public init(
        type: PayriffApplePayButtonType = .plain,
        theme: PayriffApplePayButtonTheme = .automatic,
        cornerRadius: CGFloat? = nil,
        height: CGFloat? = nil
    ) {
        self.type = type
        self.theme = theme
        self.cornerRadius = cornerRadius
        self.height = height
    }

    /// The height of a standalone button without ``height`` (`wallet.json` → `buttonStyles`).
    static let defaultHeight: CGFloat = 44
    /// The corner radius of a standalone button without ``cornerRadius``.
    static let defaultCornerRadius: CGFloat = 16
    /// No Apple Pay button is lower than this.
    static let minimumHeight: CGFloat = 40

    /// The height the button gets: ``height``, else `fallback`, at least 40.
    func resolvedHeight(default fallback: CGFloat = PayriffApplePayButtonStyle.defaultHeight) -> CGFloat {
        max(Self.minimumHeight, height ?? fallback)
    }

    /// The corner radius the button gets: ``cornerRadius``, else `fallback`, at least 0.
    func resolvedCornerRadius(default fallback: CGFloat = PayriffApplePayButtonStyle.defaultCornerRadius) -> CGFloat {
        max(0, cornerRadius ?? fallback)
    }
}

/// The words on the Apple Pay button: `PKPaymentButtonType` (CONTRACT §17.10).
public enum PayriffApplePayButtonType: String, Sendable, Hashable, CaseIterable {
    /// The Apple Pay mark alone, the default.
    case plain
    /// "Buy with Apple Pay".
    case buy
    /// "Check out with Apple Pay".
    case checkout
    /// "Book with Apple Pay".
    case book
    /// "Donate with Apple Pay".
    case donate
    /// "Order with Apple Pay".
    case order
    /// "Subscribe with Apple Pay".
    case subscribe
}

/// The colours of the Apple Pay button: `PKPaymentButtonStyle` (CONTRACT §17.10).
public enum PayriffApplePayButtonTheme: String, Sendable, Hashable, CaseIterable {
    /// Follows the appearance: a black button in light mode, a white one in dark mode. The default.
    case automatic
    /// A black button, for light backgrounds.
    case black
    /// A white button, for dark backgrounds.
    case white
    /// A white button with a black outline, for light backgrounds that are white or close to it.
    case whiteOutline
}

#if canImport(PassKit)
extension PayriffApplePayButtonType {
    /// The `PKPaymentButtonType` of this type (`wallet.json` → `buttonStyles.applePay.types`).
    var paymentButtonType: PKPaymentButtonType {
        switch self {
        case .plain: return .plain
        case .buy: return .buy
        case .checkout: return .checkout
        case .book: return .book
        case .donate: return .donate
        case .order: return .order
        case .subscribe: return .subscribe
        }
    }
}

extension PayriffApplePayButtonTheme {
    /// The `PKPaymentButtonStyle` of this theme (`wallet.json` → `buttonStyles.applePay.themes`).
    /// `automatic` follows the button's trait collection.
    var paymentButtonStyle: PKPaymentButtonStyle {
        switch self {
        case .automatic: return .automatic
        case .black: return .black
        case .white: return .white
        case .whiteOutline: return .whiteOutline
        }
    }
}
#endif
