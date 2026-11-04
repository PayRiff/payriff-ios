#if canImport(UIKit) && canImport(PassKit)
import PassKit
import UIKit

/// The official Apple Pay button (CONTRACT §17.10): `PKPaymentButton(paymentButtonType:paymentButtonStyle:)`
/// with the style's corner radius, as tall as ``height``. Nothing else draws the Apple Pay mark.
///
/// `PKPaymentButton` takes its type and style only when it is made, so another type or theme makes
/// a new button. While disabled the button shows at 50% opacity and ignores taps.
@MainActor
final class ApplePayButtonHost: UIView {
    /// Apple's button inside (internal for tests).
    private(set) var button: PKPaymentButton
    private(set) var type = PayriffApplePayButtonType.plain
    private(set) var theme = PayriffApplePayButtonTheme.automatic
    private(set) var cornerRadius = PayriffApplePayButtonStyle.defaultCornerRadius

    /// The height, at least 40 (``PayriffApplePayButtonStyle/resolvedHeight(default:)``).
    private(set) var height = PayriffApplePayButtonStyle.defaultHeight

    /// Whether ``height`` is the button's intrinsic height, the default. The payment view turns it
    /// off while the button follows its Pay button's height (CONTRACT §20.2); its constraints then
    /// give the height.
    var hasIntrinsicHeight = true {
        didSet { if hasIntrinsicHeight != oldValue { invalidateIntrinsicContentSize() } }
    }

    /// Called on the main actor when the enabled button is tapped.
    var onTap: (@MainActor () -> Void)?

    /// Whether a tap pays. Disabled, the button shows at 50% opacity.
    var isEnabled = true {
        didSet { updateEnabled() }
    }

    override init(frame: CGRect) {
        button = Self.makeButton(type: .plain, theme: .automatic)
        super.init(frame: frame)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
        install(button)
        updateEnabled()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Gives the button `style`; a `nil` height or corner radius takes `defaultHeight` and
    /// `defaultCornerRadius`.
    func apply(
        _ style: PayriffApplePayButtonStyle,
        defaultHeight: CGFloat = PayriffApplePayButtonStyle.defaultHeight,
        defaultCornerRadius: CGFloat = PayriffApplePayButtonStyle.defaultCornerRadius
    ) {
        if style.type != type || style.theme != theme {
            type = style.type
            theme = style.theme
            button.removeFromSuperview()
            button = Self.makeButton(type: type, theme: theme)
            install(button)
        }
        cornerRadius = style.resolvedCornerRadius(default: defaultCornerRadius)
        button.cornerRadius = cornerRadius
        let newHeight = style.resolvedHeight(default: defaultHeight)
        if newHeight != height {
            height = newHeight
            invalidateIntrinsicContentSize()
        }
        updateEnabled()
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: hasIntrinsicHeight ? height : UIView.noIntrinsicMetric)
    }

    private static func makeButton(type: PayriffApplePayButtonType, theme: PayriffApplePayButtonTheme) -> PKPaymentButton {
        PKPaymentButton(paymentButtonType: type.paymentButtonType, paymentButtonStyle: theme.paymentButtonStyle)
    }

    private func install(_ button: PKPaymentButton) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.cornerRadius = cornerRadius
        button.addAction(UIAction { [weak self] _ in self?.tapped() }, for: .touchUpInside)
        addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: topAnchor),
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// A tap of the button (tests call it to stand in for one).
    func tapped() {
        guard isEnabled else { return }
        onTap?()
    }

    private func updateEnabled() {
        button.isEnabled = isEnabled
        alpha = isEnabled ? 1 : 0.5
    }
}

/// The divider under the Apple Pay button of ``PayriffPaymentView`` (CONTRACT §17.9): its text
/// centred, with a 1-point line on each side, 12 points from the text.
@MainActor
final class WalletDividerView: UIView {
    let label = UILabel()
    let leadingLine = UIView()
    let trailingLine = UIView()

    /// Between a line and the text.
    static let lineSpacing: CGFloat = 12
    /// The thickness of the lines.
    static let lineThickness: CGFloat = 1
    /// The shortest a line gets when the text is long; the text wraps instead.
    static let minimumLineWidth: CGFloat = 16

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.setContentHuggingPriority(.required, for: .vertical)
        addSubview(label)
        for line in [leadingLine, trailingLine] {
            line.translatesAutoresizingMaskIntoConstraints = false
            line.isAccessibilityElement = false
            line.isUserInteractionEnabled = false
            addSubview(line)
        }
        let spacing = Self.lineSpacing
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -2 * (spacing + Self.minimumLineWidth)),
            leadingLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            leadingLine.trailingAnchor.constraint(equalTo: label.leadingAnchor, constant: -spacing),
            trailingLine.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: spacing),
            trailingLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            leadingLine.heightAnchor.constraint(equalToConstant: Self.lineThickness),
            trailingLine.heightAnchor.constraint(equalToConstant: Self.lineThickness),
            leadingLine.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            trailingLine.centerYAnchor.constraint(equalTo: label.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The divider's text.
    var text: String? {
        get { label.text }
        set { label.text = newValue }
    }

    /// The text's font and colour, and the lines' colour.
    func apply(font: UIFont, textColor: UIColor, lineColor: UIColor) {
        label.font = font
        label.textColor = textColor
        leadingLine.backgroundColor = lineColor
        trailingLine.backgroundColor = lineColor
    }
}
#endif
