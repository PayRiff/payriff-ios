import CoreGraphics

/// Where ``PayriffPaymentView`` shows the wallet button, Apple Pay on iOS (CONTRACT §20.1). Set it
/// with ``PayriffPaymentViewStyle/walletPlacement``. Without Apple Pay both placements look the
/// same: the card form, Pay, the badges and the secure line.
public enum PayriffWalletPlacement: String, Sendable, Hashable, CaseIterable {
    /// Above the card form, the default: the Apple Pay button, "Or pay by card" 16 points under it
    /// (unless ``PayriffPaymentViewStyle/showWalletDivider`` is `false`), then the card form 16
    /// points under that.
    case top
    /// Under the Pay button: the card form and Pay come first, then the Apple Pay button 12 points
    /// under Pay, then the error line, the badges and the secure line. There is no divider, so
    /// ``PayriffPaymentViewStyle/showWalletDivider`` and ``PayriffPaymentViewStyle/walletDividerText``
    /// have no effect.
    case belowPayButton
}

/// The content of ``PayriffPaymentView`` from top to bottom, with the space above each part
/// (CONTRACT §16.14, §17.9, §20.1), and the height of its wallet button (§20.2). This file is free
/// of UIKit, so `swift test` checks the rules on a Mac (`wallet.json` → `viewPlacement`,
/// `viewWalletHeight`); ``PayriffPaymentView`` renders them.
enum PaymentViewLayout {
    /// A part of the content. The footer is laid out apart (CONTRACT §16.14). The raw values are
    /// the parts' names in `wallet.json`.
    enum Part: String, Hashable, Sendable, CaseIterable {
        /// The Apple Pay button.
        case walletButton
        /// "Or pay by card" under the Apple Pay button.
        case walletDivider
        /// The card form.
        case form
        /// The Pay button.
        case payButton
        /// Why the order cannot be paid.
        case error
        /// The Mastercard and Visa badges.
        case badges
        /// The lock and "Proceed securely by PCI DSS".
        case secureNote
    }

    /// A part that shows, and the space above it.
    struct Item: Hashable, Sendable {
        let part: Part
        /// In points; 0 for the first part.
        let gapAbove: CGFloat
    }

    /// Between the form and Pay, above the badges, and above any other part without a gap of
    /// its own.
    static let sectionSpacing: CGFloat = 24
    /// Under the wallet button above the form, and under its divider.
    static let walletSpacing: CGFloat = 16
    /// Between Pay and the wallet button under it.
    static let walletBelowPaySpacing: CGFloat = 12
    /// Above the error line.
    static let errorSpacing: CGFloat = 8
    /// Between the badges and the secure line.
    static let secureSpacing: CGFloat = 20

    /// Every part in the order of `placement`, shown or not.
    static func order(_ placement: PayriffWalletPlacement) -> [Part] {
        switch placement {
        case .top: return [.walletButton, .walletDivider, .form, .payButton, .error, .badges, .secureNote]
        case .belowPayButton: return [.form, .payButton, .walletButton, .walletDivider, .error, .badges, .secureNote]
        }
    }

    /// The parts that show, top to bottom, each with the space above it.
    ///
    /// - Parameters:
    ///   - walletPlacement: The style's ``PayriffPaymentViewStyle/walletPlacement``.
    ///   - showWalletDivider: The style's ``PayriffPaymentViewStyle/showWalletDivider``.
    ///   - showBadges: The style's ``PayriffPaymentViewStyle/showBadges``.
    ///   - showSecureNote: The style's ``PayriffPaymentViewStyle/showSecureNote``.
    ///   - showsWallet: Whether the wallet button shows: a wallet is offered.
    ///   - showsError: Whether the error line under Pay shows.
    static func content(
        walletPlacement: PayriffWalletPlacement,
        showWalletDivider: Bool,
        showBadges: Bool,
        showSecureNote: Bool,
        showsWallet: Bool,
        showsError: Bool
    ) -> [Item] {
        let showsDivider = showsWalletDivider(walletPlacement: walletPlacement, showWalletDivider: showWalletDivider, showsWallet: showsWallet)
        var items: [Item] = []
        for part in order(walletPlacement) {
            let shows: Bool
            switch part {
            case .walletButton: shows = showsWallet
            case .walletDivider: shows = showsDivider
            case .form, .payButton: shows = true
            case .error: shows = showsError
            case .badges: shows = showBadges
            case .secureNote: shows = showSecureNote
            }
            guard shows else { continue }
            items.append(Item(part: part, gapAbove: items.last.map { gap(from: $0.part, to: part) } ?? 0))
        }
        return items
    }

    /// Whether the divider shows: under a wallet button above the form, unless the style hides it.
    static func showsWalletDivider(walletPlacement: PayriffWalletPlacement, showWalletDivider: Bool, showsWallet: Bool) -> Bool {
        showsWallet && showWalletDivider && walletPlacement == .top
    }

    /// The space between two parts that show one under the other.
    private static func gap(from above: Part, to below: Part) -> CGFloat {
        switch (above, below) {
        case (.walletButton, .walletDivider), (.walletButton, .form), (.walletDivider, .form): return walletSpacing
        case (.payButton, .walletButton): return walletBelowPaySpacing
        case (.payButton, .error), (.walletButton, .error): return errorSpacing
        case (.badges, .secureNote): return secureSpacing
        default: return sectionSpacing
        }
    }

    /// The wallet button's height (CONTRACT §20.2): the wallet style's `height`, else the Pay
    /// button's height as laid out, which grows with Dynamic Type; at least 40 (§17.10). The view's
    /// constraints give the button this height in the same layout pass as Pay's.
    static func walletHeight(styleHeight: CGFloat?, payButtonHeight: CGFloat) -> CGFloat {
        max(PayriffApplePayButtonStyle.minimumHeight, styleHeight ?? payButtonHeight)
    }
}
