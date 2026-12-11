#if canImport(UIKit) && canImport(WebKit) && canImport(PassKit)
import Foundation
import PassKit
import Testing
import UIKit
@testable import Payriff

extension GlobalStateTests {
    /// Apple Pay in ``PayriffPaymentView`` and ``PayriffApplePayButton`` (CONTRACT §17.9, §17.10),
    /// with a fake Apple Pay sheet and a fake Client API. Nested here because they configure the
    /// SDK and replace its services.
    @MainActor
    @Suite("Apple Pay (UIKit)")
    struct ApplePayUI {
        typealias Bodies = CardBodies

        /// Configures the SDK with Apple Pay on a fake device and a fake Client API.
        @discardableResult
        private func configure(
            applePay: PayriffApplePayConfig? = WalletFixtures.config,
            canPay: Bool = true,
            order: RoutedClientAPI.Reply = Bodies.order(methods: ["CARD", "APPLE_PAY"]),
            moreOrders: [RoutedClientAPI.Reply] = [],
            pay: RoutedClientAPI.Reply = Bodies.checkStatus,
            status: String = "APPROVED",
            region: PayriffRegion = .az,
            enableLogging: Bool = false,
            deviceChecks: DeviceCheckCounter? = nil
        ) -> (api: RoutedClientAPI, sheet: FakeApplePaySheet) {
            Payriff.reset()
            let api = RoutedClientAPI([.order: [order] + moreOrders, .pay: [pay], .status: [Bodies.status(status)]])
            let sheet = FakeApplePaySheet()
            Payriff.services.transport = api.transport
            Payriff.services.clock = FakeClock(autoAdvance: false)
            Payriff.services.deviceSignals = { [] }
            Payriff.services.applePay = FakeApplePayPlatform(canPay: canPay, sheet: sheet, checks: deviceChecks)
            Payriff.services.appName = { "Example Shop" }
            Payriff.configure(PayriffConfig(publishableKey: GlobalStateTests.publishableKey, environment: .sandbox, region: region, enableLogging: enableLogging, applePay: applePay))
            return (api, sheet)
        }

        private static let paid = PayriffPayment(
            orderId: "o1",
            status: .approved,
            rawStatus: "APPROVED",
            amount: Decimal(string: "10.5", locale: Locale(identifier: "en_US_POSIX")),
            currency: "AZN"
        )

        /// A payment view that appeared and read its order.
        private func loadedView(language: PayriffLanguage = .en, style: PayriffPaymentViewStyle = PayriffPaymentViewStyle(), onResult: (@MainActor (PayriffResult) -> Void)? = nil) async throws -> PayriffPaymentView {
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: language, style: style, onResult: onResult)
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
            view.appear()
            try await waitUntil(timeout: 10, "the order") { view.state.loadedOrder != nil }
            view.layoutIfNeeded()
            return view
        }

        private func frame(_ part: UIView, in view: PayriffPaymentView) -> CGRect {
            part.convert(part.bounds, to: view.contentStack)
        }

        /// Lays `view` out again after a change. A view outside a window lays out only from its
        /// root; in a window UIKit does this by itself.
        private func relayout(_ view: UIView) {
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }

        // MARK: - Payment view

        @Test("The payment view: the Apple Pay button, 16, 'Or pay by card', 16, then the card form, once Apple Pay is offered")
        func paymentViewWalletRow() async throws {
            configure()
            defer { Payriff.reset() }
            let view = try await loadedView()
            #expect(!view.applePayButton.isHidden && !view.walletDivider.isHidden)
            #expect(Array(view.contentStack.arrangedSubviews.prefix(3)) == [view.applePayButton, view.walletDivider, view.form])
            #expect(view.walletDivider.text == "Or pay by card")
            let button = frame(view.applePayButton, in: view)
            let divider = frame(view.walletDivider, in: view)
            let form = frame(view.form, in: view)
            #expect(button.minY == 0 && button.width == view.contentStack.bounds.width, "full width, first")
            #expect(button.height == 44, "the view's button height")
            #expect(abs(divider.minY - button.maxY - 16) < 0.5)
            #expect(abs(form.minY - divider.maxY - 16) < 0.5)
            #expect(view.applePayButton.button.cornerRadius == 16, "the view's button corner radius")
            #expect(view.applePayButton.isEnabled && view.applePayButton.alpha == 1, "usable before the form is complete")
            #expect(!view.payButton.isEnabled, "Pay waits for the card")

            // The divider: 12 pt regular in the secondary colour, a 1-point line in the border colour on each side, 12 from the text.
            let label = view.walletDivider.label
            #expect(label.font.pointSize == UIFontMetrics(forTextStyle: .caption1).scaledValue(for: 12))
            #expect(label.textColor == view.style.secondaryTextColor)
            for line in [view.walletDivider.leadingLine, view.walletDivider.trailingLine] {
                #expect(line.bounds.height == 1)
                #expect(line.backgroundColor == view.style.formStyle.borderColor)
            }
            #expect(abs(label.frame.minX - view.walletDivider.leadingLine.frame.maxX - 12) < 0.5)
            #expect(abs(view.walletDivider.trailingLine.frame.minX - label.frame.maxX - 12) < 0.5)
            #expect(abs(view.walletDivider.leadingLine.frame.width - view.walletDivider.trailingLine.frame.width) < 0.5, "centred")

            view.language = .az
            #expect(view.walletDivider.text == "Və ya kartla ödəyin")
            view.language = .ru
            #expect(view.walletDivider.text == "Или оплатите картой")
            view.style.walletDividerText = "  Or use a card \n"
            #expect(view.walletDivider.text == "Or use a card", "trimmed, in every language")
            view.style.walletDividerText = " "
            #expect(view.walletDivider.text == "Или оплатите картой", "blank counts as nil")
            view.style.showWalletDivider = false
            relayout(view)
            #expect(view.walletDivider.isHidden && !view.applePayButton.isHidden)
            #expect(abs(frame(view.form, in: view).minY - frame(view.applePayButton, in: view).maxY - 16) < 0.5)
        }

        @Test("Without Apple Pay the layout is exactly the card screen's: no button, no divider, no gap")
        func paymentViewWithoutWallet() async throws {
            configure(applePay: nil)
            defer { Payriff.reset() }
            let plain = try await loadedView()
            #expect(plain.applePayButton.isHidden && plain.walletDivider.isHidden)
            #expect(frame(plain.form, in: plain).minY == 0, "the form comes first")
            #expect(!plain.walletHeightConstraints.isEmpty && plain.walletHeightConstraints.allSatisfy { !$0.isActive }, "nothing ties the hidden button to Pay")
            let cardHeight = plain.fittingHeight(forWidth: 390)

            // Each unmet condition keeps the card layout.
            let cases: [(String, @MainActor () -> Void)] = [
                ("an invalid configuration", { configure(applePay: PayriffApplePayConfig(merchantIdentifier: "com.example")) }),
                ("a device that cannot pay", { configure(canPay: false) }),
            ]
            for (name, setUp) in cases {
                setUp()
                let view = try await loadedView()
                #expect(view.applePayButton.isHidden && view.walletDivider.isHidden, "\(name)")
                #expect(view.fittingHeight(forWidth: 390) == cardHeight, "\(name)")
            }
            // A paid order: no Apple Pay; the card screen shows why it cannot be paid, with or without Apple Pay.
            let paidOrder = Bodies.order(status: "APPROVED", methods: ["CARD", "APPLE_PAY"])
            configure(applePay: nil, order: paidOrder)
            let paidHeight = try await loadedView().fittingHeight(forWidth: 390)
            configure(order: paidOrder)
            let paid = try await loadedView()
            #expect(paid.applePayButton.isHidden && paid.walletDivider.isHidden)
            #expect(paid.fittingHeight(forWidth: 390) == paidHeight)

            configure()
            let wallet = try await loadedView()
            let dividerHeight = wallet.walletDivider.bounds.height
            #expect(dividerHeight > 0)
            // Whole points: the wallet row adds the button, the divider and two gaps of 16.
            #expect(abs(wallet.fittingHeight(forWidth: 390) - (cardHeight + 44 + 16 + dividerHeight + 16)) <= 1)
            #expect(wallet.laidOutFittingHeight == wallet.fittingHeight(forWidth: 390))
        }

        @Test("The Apple Pay button's style: type and theme make a new PKPaymentButton; nil height and corner radius take the view's; at least 40, never negative")
        func paymentViewWalletStyle() async throws {
            configure()
            defer { Payriff.reset() }
            var style = PayriffPaymentViewStyle()
            style.buttonHeight = 52
            style.buttonCornerRadius = 8
            let view = try await loadedView(style: style)
            #expect(view.applePayButton.height == 52 && view.applePayButton.bounds.height == 52)
            #expect(view.payButton.bounds.height == 52, "as tall as Pay")
            #expect(view.walletHeightConstraints.allSatisfy(\.isActive) && !view.applePayButton.hasIntrinsicHeight)
            #expect(view.applePayButton.button.cornerRadius == 8)
            let original = view.applePayButton.button
            view.style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: 4, height: 48)
            relayout(view)
            #expect(view.applePayButton.button !== original, "PKPaymentButton takes its type and style when it is made")
            #expect(view.applePayButton.type == .buy && view.applePayButton.theme == .black)
            #expect(view.applePayButton.button.superview === view.applePayButton && original.superview == nil)
            #expect(view.applePayButton.button.cornerRadius == 4)
            #expect(view.applePayButton.bounds.height == 48)
            #expect(view.walletHeightConstraints.allSatisfy { !$0.isActive } && view.applePayButton.hasIntrinsicHeight, "the style's height, not Pay's")
            view.style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: -2, height: 30)
            relayout(view)
            #expect(view.applePayButton.button.cornerRadius == 0)
            #expect(view.applePayButton.bounds.height == 40)
            view.style.buttonHeight = 20
            view.style.applePayButton = PayriffApplePayButtonStyle()
            relayout(view)
            #expect(view.applePayButton.bounds.height == 40, "also the view's own height")
            #expect(view.payButton.bounds.height < 40, "a Pay lower than 40 keeps its height; only the Apple Pay button is raised")
            // The button is Apple's: nothing else draws the mark.
            #expect(view.applePayButton.subviews == [view.applePayButton.button])
        }

        @Test("Apple Pay pays the order: the form locks, Pay spins and the button dims meanwhile; the result goes to onResult")
        func paymentViewPays() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            var results: [PayriffResult] = []
            let view = try await loadedView { results.append($0) }
            view.applePayButton.tapped()
            #expect(Payriff.isPaymentInProgress)
            #expect(view.form.isProcessing && view.form.textField(for: .number)?.isEnabled == false)
            #expect(view.payButton.isBusy && !view.payButton.isEnabled)
            #expect(!view.applePayButton.isEnabled && view.applePayButton.alpha == 0.5)
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            #expect(sheet.request == ApplePayRequest(
                merchantIdentifier: "merchant.com.example.shop",
                countryCode: "AZ",
                currencyCode: "AZN",
                label: "Test Merchant",
                amount: "10.50"
            ))
            // A card payment cannot start meanwhile.
            let card = await Payriff.confirmCardPayment(PayriffCardForm(showsHolder: false), orderId: "o1", clientSecret: GlobalStateTests.clientSecret)
            #expect(card.error?.code == .paymentInProgress)

            sheet.authorize()
            try await waitUntil(timeout: 10, "the result") { !results.isEmpty }
            #expect(results == [.success(Self.paid)])
            #expect(!Payriff.isPaymentInProgress)
            #expect(!view.form.isProcessing)
            #expect(!view.payButton.isEnabled && !view.applePayButton.isEnabled, "the order is not paid again")
            let pay = try #require(api.requests(.pay).first)
            let bodyData = try #require(pay.httpBody)
            let body = try #require(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            #expect(body["method"] as? String == "APPLE_PAY")
            #expect(body["encryptedMessage"] as? String == WalletFixtures.applePayToken)
            #expect(pay.value(forHTTPHeaderField: "x-secret-key") == nil)
            #expect(api.requests(.order).count == 1, "the order is read once, when the view appears")
        }

        @Test("Closing the Apple Pay sheet reports nothing; the customer can try again or pay by card")
        func paymentViewClosed() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            var results: [PayriffResult] = []
            let view = try await loadedView { results.append($0) }
            view.applePayButton.tapped()
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            sheet.close()
            try await waitUntil(timeout: 10, "the close") { !Payriff.isPaymentInProgress }
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(results.isEmpty)
            #expect(!view.form.isProcessing && !view.payButton.isBusy)
            #expect(view.applePayButton.isEnabled && view.applePayButton.alpha == 1)
            #expect(api.requests(.pay).isEmpty)
        }

        @Test("An order without CARD shows view.notPayable under Pay, while the Apple Pay button stays usable")
        func paymentViewWalletOnlyOrder() async throws {
            configure(order: Bodies.order(methods: ["APPLE_PAY"]))
            defer { Payriff.reset() }
            let view = try await loadedView()
            #expect(view.errorLabel.text == "This order cannot be paid by card" && !view.errorLabel.isHidden)
            #expect(!view.payButton.isEnabled)
            #expect(!view.applePayButton.isHidden && view.applePayButton.isEnabled)
        }

        @Test("On the tap, a compromised device: DEVICE_COMPROMISED, no sheet, and the Apple Pay button goes")
        func paymentViewDeviceRefusedOnTap() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            var results: [PayriffResult] = []
            let view = try await loadedView { results.append($0) }
            Payriff.services.deviceSignals = { [.frida] }
            view.applePayButton.tapped()
            try await waitUntil(timeout: 10, "the result") { !results.isEmpty }
            #expect(results == [.failed(.deviceCompromised)])
            #expect(sheet.events.isEmpty, "no sheet")
            #expect(api.requests(.pay).isEmpty)
            #expect(view.applePayButton.isHidden && view.walletDivider.isHidden)
            #expect(view.walletHeightConstraints.allSatisfy { !$0.isActive }, "a hidden button does not follow Pay")
            #expect(view.errorLabel.text == "Card payments aren't available on this device for security reasons")
        }

        @Test("Right before POST /pay the device is checked again: a refusal fails the sheet and sends nothing")
        func paymentViewDeviceRefusedBeforePay() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            var results: [PayriffResult] = []
            let view = try await loadedView { results.append($0) }
            view.applePayButton.tapped()
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            Payriff.services.deviceSignals = { [.hookingLibrary] }
            sheet.authorize()
            try await waitUntil(timeout: 10, "the result") { !results.isEmpty }
            #expect(results == [.failed(.deviceCompromised)])
            #expect(sheet.completions == [.failure])
            #expect(api.requests(.pay).isEmpty)
        }

        // MARK: - Placement, height and reveal (CONTRACT §20, revision 11)

        /// The parts of the view's content that show, top to bottom, with their frames in the
        /// content stack.
        private func shownParts(of view: PayriffPaymentView) -> [(part: PaymentViewLayout.Part, frame: CGRect)] {
            view.contentStack.arrangedSubviews.filter { !$0.isHidden }.compactMap { shown in
                PaymentViewLayout.Part.allCases.first { view.partView($0) === shown }.map { ($0, frame(shown, in: view)) }
            }
        }

        /// Checks that the Apple Pay button is as tall as the laid-out Pay button (CONTRACT §20.2),
        /// to the pixel: each edge of a frame is rounded to the screen's pixels.
        private func expectWalletFollowsPay(_ view: PayriffPaymentView, _ comment: Comment) {
            let pay = view.payButton.bounds.height
            let wallet = view.applePayButton.bounds.height
            let pixel = 1 / max(1, view.traitCollection.displayScale)
            #expect(pay >= view.style.buttonHeight, "\(comment)")
            #expect(abs(wallet - pay) <= pixel + 0.001, "as tall as Pay (\(wallet) and \(pay)): \(comment)")
            #expect(abs(wallet - PaymentViewLayout.walletHeight(styleHeight: nil, payButtonHeight: pay)) <= pixel + 0.001, "\(comment)")
            #expect(view.walletHeightConstraints.allSatisfy(\.isActive) && !view.applePayButton.hasIntrinsicHeight, "\(comment)")
        }

        /// Checks that Pay's title is one line, cut with an ellipsis, as before revision 11.
        private func expectOneTruncatedLine(_ label: UILabel, _ comment: Comment) {
            #expect(label.numberOfLines == 1 && label.lineBreakMode == .byTruncatingTail, "\(comment)")
            #expect(label.bounds.height < label.font.lineHeight * 1.5, "one line: \(comment)")
            #expect(label.intrinsicContentSize.width > label.bounds.width + 1, "truncated: \(comment)")
        }

        /// Gives the view a text size and lays it out again (iOS 17: a trait override).
        @available(iOS 17.0, *)
        private func setTextSize(_ category: UIContentSizeCategory, of view: PayriffPaymentView) {
            view.traitOverrides.preferredContentSizeCategory = category
            view.updateTraitsIfNeeded()
            relayout(view)
            // The fonts' new sizes change the parts' heights: settle the layout.
            relayout(view)
        }

        @Test("wallet.json viewPlacement in the laid-out view: the parts that show, top to bottom, and the space above each", arguments: WalletVectors.viewPlacementCases)
        func paymentViewPlacement(_ vector: WalletVectors.ViewPlacement.Case) async throws {
            // Without a configuration there is no Apple Pay; an order without CARD shows
            // view.notPayable under Pay while Apple Pay stays offered.
            configure(applePay: vector.walletShown ? WalletFixtures.config : nil, order: Bodies.order(methods: vector.errorShown ? ["APPLE_PAY"] : ["CARD"]))
            defer { Payriff.reset() }
            var style = PayriffPaymentViewStyle()
            style.walletPlacement = try #require(PayriffWalletPlacement(rawValue: vector.style.walletPlacement))
            style.showWalletDivider = vector.style.showWalletDivider
            style.showBadges = vector.style.showBadges
            style.showSecureNote = vector.style.showSecureNote
            let view = try await loadedView(style: style)
            #expect(view.contentStack.arrangedSubviews == PaymentViewLayout.order(style.walletPlacement).map { view.partView($0) })
            let shown = shownParts(of: view)
            #expect(shown.map(\.part.rawValue) == vector.expect.map(\.part))
            var above: CGRect?
            for ((part, rect), expected) in zip(shown, vector.expect) {
                let gap = above.map { rect.minY - $0.maxY } ?? rect.minY
                #expect(abs(Double(gap) - expected.gapAbove) < 0.5, "the space above \(part.rawValue): \(gap)")
                above = rect
            }
            #expect(abs(view.contentStack.bounds.height - (above?.maxY ?? 0)) < 0.5, "nothing under the last part")
            if vector.walletShown {
                expectWalletFollowsPay(view, "\(vector.name)")
            }
        }

        @Test("CONTRACT §20.1: belowPayButton lays the Apple Pay button out right under Pay, 12 below it, full width and as tall as Pay, without the divider; the placement changes at runtime")
        func paymentViewWalletBelowPay() async throws {
            configure()
            defer { Payriff.reset() }
            #expect(PayriffPaymentViewStyle().walletPlacement == .top, "the default")
            #expect(PayriffPaymentViewStyle(walletPlacement: .belowPayButton).walletPlacement == .belowPayButton)
            var style = PayriffPaymentViewStyle()
            style.walletPlacement = .belowPayButton
            let view = try await loadedView(style: style)
            let below: [UIView] = [view.form, view.payButton, view.applePayButton, view.walletDivider, view.errorLabel, view.badgesView, view.secureView]
            #expect(view.contentStack.arrangedSubviews == below)
            #expect(!view.applePayButton.isHidden && view.walletDivider.isHidden, "no divider, whatever showWalletDivider says")

            func expectBelowPay(_ comment: Comment) {
                let form = frame(view.form, in: view)
                let pay = frame(view.payButton, in: view)
                let button = frame(view.applePayButton, in: view)
                let badges = frame(view.badgesView, in: view)
                #expect(form.minY == 0, "the form comes first: \(comment)")
                #expect(abs(pay.minY - form.maxY - 24) < 0.5, "\(comment)")
                #expect(abs(button.minY - pay.maxY - 12) < 0.5, "12 under Pay: \(comment)")
                #expect(button.minX == pay.minX && button.width == pay.width && button.width == view.contentStack.bounds.width, "full width: \(comment)")
                #expect(button.height == pay.height && button.height == 44, "as tall as Pay: \(comment)")
                #expect(abs(badges.minY - button.maxY - 24) < 0.5, "the badges 24 under it: \(comment)")
            }
            expectBelowPay("below Pay")

            // The style changes at runtime: above the form with the divider, then under Pay again.
            // The parts keep their state.
            let number = try #require(view.form.textField(for: .number))
            _ = view.form.textField(number, shouldChangeCharactersIn: NSRange(location: 0, length: 0), replacementString: "4242")
            view.style.walletPlacement = .top
            relayout(view)
            #expect(view.contentStack.arrangedSubviews == [view.applePayButton, view.walletDivider, view.form, view.payButton, view.errorLabel, view.badgesView, view.secureView])
            #expect(!view.walletDivider.isHidden)
            let button = frame(view.applePayButton, in: view)
            let divider = frame(view.walletDivider, in: view)
            #expect(button.minY == 0 && button.height == 44)
            #expect(abs(divider.minY - button.maxY - 16) < 0.5 && abs(frame(view.form, in: view).minY - divider.maxY - 16) < 0.5)
            view.style.walletPlacement = .belowPayButton
            relayout(view)
            #expect(view.contentStack.arrangedSubviews == below && view.walletDivider.isHidden)
            expectBelowPay("under Pay again")
            #expect(number.text?.filter(\.isNumber) == "4242", "the form keeps what the customer typed")
            #expect(view.walletDivider.text == "Or pay by card", "the divider keeps its text for the top")
        }

        @Test("CONTRACT §20.2: without a height of its style the Apple Pay button is exactly as tall as Pay in both placements: at the default text size, at .accessibilityExtraExtraExtraLarge, with a long payButtonTitle that stays one line, and while Pay spins")
        func paymentViewWalletFollowsPay() async throws {
            guard #available(iOS 17.0, *) else { return }
            configure()
            defer { Payriff.reset() }
            for placement in PayriffWalletPlacement.allCases {
                var style = PayriffPaymentViewStyle()
                style.walletPlacement = placement
                let view = try await loadedView(style: style)
                #expect(view.payButton.bounds.height == 44 && view.applePayButton.bounds.height == 44, "\(placement)")
                expectWalletFollowsPay(view, "\(placement), the default text size")

                // The largest accessibility size: Pay grows with its title, the button with it.
                setTextSize(.accessibilityExtraExtraExtraLarge, of: view)
                #expect(view.payButton.titleLabel.font.pointSize > 40, "the title follows the text size")
                let large = view.payButton.bounds.height
                #expect(large > 60, "Pay grew: \(large)")
                expectWalletFollowsPay(view, "\(placement), .accessibilityExtraExtraExtraLarge")

                // A height of the style wins, also over a taller Pay.
                view.style.applePayButton = PayriffApplePayButtonStyle(height: 56)
                relayout(view)
                #expect(view.applePayButton.bounds.height == 56 && view.payButton.bounds.height == large, "\(placement)")
                #expect(view.walletHeightConstraints.allSatisfy { !$0.isActive })
                view.style.applePayButton = PayriffApplePayButtonStyle()
                relayout(view)
                expectWalletFollowsPay(view, "\(placement), .accessibilityExtraExtraExtraLarge again")

                // A long title stays one line and is truncated; Pay keeps its height.
                view.style.payButtonTitle = "Pay for this order now with any Visa or Mastercard card, safely and at once"
                relayout(view)
                expectOneTruncatedLine(view.payButton.titleLabel, "\(placement), .accessibilityExtraExtraExtraLarge")
                #expect(view.payButton.bounds.height == large)
                expectWalletFollowsPay(view, "\(placement), a long title at .accessibilityExtraExtraExtraLarge")
                setTextSize(.large, of: view)
                expectOneTruncatedLine(view.payButton.titleLabel, "\(placement), the default text size")
                #expect(view.payButton.bounds.height == 44)
                expectWalletFollowsPay(view, "\(placement), a long title")

                // While Pay shows its spinner, Pay keeps its height and the button follows it.
                view.payButton.isBusy = true
                relayout(view)
                #expect(view.payButton.spinner.isAnimating && view.payButton.bounds.height == 44)
                expectWalletFollowsPay(view, "\(placement), Pay spins")
            }
        }

        /// What the payment view shows of Apple Pay, and Pay's title.
        private struct ApplePayLook: Equatable {
            let shown: Bool
            let dividerShown: Bool
            let enabled: Bool
            let alpha: CGFloat
            let title: String

            @MainActor
            init(_ view: PayriffPaymentView) {
                shown = !view.applePayButton.isHidden
                dividerShown = !view.walletDivider.isHidden
                enabled = view.applePayButton.isEnabled
                alpha = view.applePayButton.alpha
                title = view.payButton.title
            }
        }

        @Test("wallet.json viewReveal, iOS cases (CONTRACT §20.3): the device is asked when the view appears; a yes shows the button at once, disabled; the order is applied as soon as it arrives and enables or hides it", arguments: WalletVectors.iosViewRevealCases)
        func paymentViewReveal(_ vector: WalletVectors.ViewReveal.Case) async throws {
            let checks = DeviceCheckCounter()
            // An order the wallet cannot pay is not CREATED or PENDING (CONTRACT §17.3 point 2).
            let order: RoutedClientAPI.Reply = vector.loadFails ? .network : Bodies.order(status: vector.orderOffered ? "CREATED" : "APPROVED", methods: ["CARD"])
            configure(applePay: vector.walletConfigured ? WalletFixtures.config : nil, canPay: vector.deviceAnswer ?? false, order: order, deviceChecks: checks)
            defer { Payriff.reset() }
            let clock = try #require(Payriff.services.clock as? FakeClock)

            var applied: [(look: ApplePayLook, sleepers: Int)] = []
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
            view.onOrderLoaded = { [unowned view] _ in applied.append((ApplePayLook(view), clock.pendingSleepers)) }
            view.onLoadFailed = { [unowned view] _ in applied.append((ApplePayLook(view), clock.pendingSleepers)) }
            view.appear()

            // The view appeared and reads the order: the device was asked at once, before the
            // order answers. On iOS canMakePayments answers then, so walletShownAtMs is negative.
            #expect(checks.count == (vector.expect.deviceCheckStarted ? 1 : 0))
            let before = ApplePayLook(view)
            let shownBefore = vector.expect.walletShownAtMs.map { $0 < 0 } ?? false
            #expect(before.shown == shownBefore && before.dividerShown == shownBefore, "with top, the divider comes with the button")
            #expect(!before.enabled && before.title == "Pay", "the order is not applied yet")
            if shownBefore {
                #expect(before.alpha == 0.5, "disabled at 50%, like Pay")
                view.layoutIfNeeded()
                #expect(frame(view.applePayButton, in: view).minY == 0, "in its place")
                expectWalletFollowsPay(view, "before the order")
            }

            try await waitUntil(timeout: 10, "the order") { !applied.isEmpty }
            let (after, sleepers) = try #require(applied.first)
            // Applied as soon as it arrives (orderAppliedAfterMs 0): nothing waits for the device.
            #expect(vector.expect.orderAppliedAfterMs == 0 && sleepers == 0)
            #expect(after.title == (vector.loadFails ? "Pay" : "Pay 10.50 AZN"))
            let shownAfter = vector.expect.walletShownAtMs != nil && vector.expect.walletHiddenAtMs == nil
            let enabledAfter = vector.expect.walletEnabledAtMs != nil
            #expect(after.shown == shownAfter && after.dividerShown == shownAfter)
            #expect(after.enabled == enabledAfter)
            if after.shown {
                #expect(after.alpha == (after.enabled ? 1 : 0.5))
            }
            // Nothing changes later for this order, and the device is not asked again.
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(applied.count == 1 && ApplePayLook(view) == after)
            #expect(checks.count == (vector.expect.deviceCheckStarted ? 1 : 0))
        }

        @Test("CONTRACT §20.3: the device is asked once, when the view appears, with the region's networks; a no never shows the button; the availability line is logged once, with the order")
        func paymentViewDeviceCheck() async throws {
            let recorder = LogRecorder()
            recorder.install()
            defer { PayriffLogger.onLog = nil }
            let checks = DeviceCheckCounter()
            configure(canPay: false, region: .ksa, enableLogging: true, deviceChecks: checks)
            defer { Payriff.reset() }
            var loaded = 0
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
            view.onOrderLoaded = { _ in loaded += 1 }
            view.appear()
            #expect(checks.regions == [.ksa], "asked at once, with mada, Visa and Mastercard")
            #expect(view.applePayButton.isHidden && view.walletDivider.isHidden, "a no never shows the button")
            try await waitUntil(timeout: 10, "the order") { loaded == 1 }
            #expect(view.applePayButton.isHidden && view.walletDivider.isHidden)
            #expect(checks.count == 1, "not asked again when the order arrives")
            let lines = recorder.all.map(\.message).filter { $0.contains("Apple Pay offered") }
            #expect(lines.count == 1 && lines.first?.contains("this device cannot pay with Apple Pay (mada, Visa or Mastercard, 3-D Secure)") == true, "\(lines)")
            view.appear()
            #expect(checks.count == 1, "a loaded order is not read again, and the device is not asked again")
        }

        @Test("CONTRACT §20.3: a new read after a failed one, or another order, asks the device again, shows the button disabled again and lets the order decide")
        func paymentViewRevealResets() async throws {
            let checks = DeviceCheckCounter()
            configure(order: .network, moreOrders: [Bodies.order(methods: ["CARD"])], deviceChecks: checks)
            defer { Payriff.reset() }
            var events: [String] = []
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
            view.onOrderLoaded = { _ in events.append("loaded") }
            view.onLoadFailed = { error in events.append("failed \(error.code.rawValue)") }
            view.appear()
            #expect(checks.count == 1 && !view.applePayButton.isHidden && !view.applePayButton.isEnabled)
            try await waitUntil(timeout: 10, "the failure") { events == ["failed NETWORK_ERROR"] }
            #expect(view.applePayButton.isHidden && view.walletDivider.isHidden, "a failed read hides it")
            #expect(view.walletHeightConstraints.allSatisfy { !$0.isActive })

            // The view appears again and reads the order again.
            view.appear()
            #expect(checks.count == 2 && !view.applePayButton.isHidden && !view.walletDivider.isHidden && !view.applePayButton.isEnabled)
            try await waitUntil(timeout: 10, "the order") { events.count == 2 }
            #expect(events.last == "loaded" && view.applePayButton.isEnabled && view.applePayButton.alpha == 1)

            // Another order: the previous one's Apple Pay is gone until the view asks again.
            view.setOrder(orderId: "o2", clientSecret: GlobalStateTests.clientSecret)
            #expect(view.applePayButton.isHidden && view.walletDivider.isHidden && !view.applePayButton.isEnabled)
            view.appear()
            #expect(checks.count == 3 && !view.applePayButton.isHidden && !view.applePayButton.isEnabled, "disabled until the new order arrives")
            try await waitUntil(timeout: 10, "the new order") { events.count == 3 }
            #expect(view.applePayButton.isEnabled)
        }

        @Test("CONTRACT §20.3: the Apple Pay button and the divider show when the view appears, in their place, as tall as Pay and disabled at 50%, without animation; the order only enables the button")
        func paymentViewShowsBeforeTheOrder() async throws {
            let (_, sheet) = configure()
            defer { Payriff.reset() }

            /// Where the parts are, in the content stack.
            struct Frames: Equatable {
                let button: CGRect
                let divider: CGRect
                let form: CGRect
                let payHeight: CGFloat
            }
            func frames(_ view: PayriffPaymentView) -> Frames {
                Frames(
                    button: frame(view.applePayButton, in: view),
                    divider: frame(view.walletDivider, in: view),
                    form: frame(view.form, in: view),
                    payHeight: view.payButton.bounds.height
                )
            }
            func animations(_ view: PayriffPaymentView) -> [String] {
                [view.applePayButton.layer, view.walletDivider.layer, view.form.layer, view.payButton.layer, view.contentStack.layer]
                    .flatMap { $0.animationKeys() ?? [] }
            }

            var applied: [(look: ApplePayLook, frames: Frames, animations: [String])] = []
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            view.frame = window.bounds
            view.onOrderLoaded = { [unowned view] _ in
                view.layoutIfNeeded()
                applied.append((ApplePayLook(view), frames(view), animations(view)))
            }
            window.addSubview(view)
            window.isHidden = false
            defer { window.isHidden = true }
            // The view appeared and reads the order: Apple Pay shows already, disabled.
            let before = ApplePayLook(view)
            #expect(before.shown && before.dividerShown && !before.enabled && before.alpha == 0.5 && before.title == "Pay")
            window.layoutIfNeeded()
            let first = frames(view)
            #expect(first.button.minY == 0 && first.button.height == first.payHeight && first.button.height == 44, "in its place, as tall as Pay")
            #expect(abs(first.divider.minY - first.button.maxY - 16) < 0.5 && abs(first.form.minY - first.divider.maxY - 16) < 0.5)
            #expect(animations(view).isEmpty, "no slide or fade")
            view.applePayButton.tapped()
            #expect(sheet.events.isEmpty && !Payriff.isPaymentInProgress, "a tap does nothing before the order")

            try await waitUntil(timeout: 10, "the order") { !applied.isEmpty }
            let (after, moved, animated) = try #require(applied.first)
            #expect(after.title == "Pay 10.50 AZN" && after.shown && after.dividerShown, "the order is applied")
            #expect(after.enabled && after.alpha == 1, "the order enables the button")
            #expect(moved == first, "nothing moves: only the opacity marks the order")
            #expect(animated.isEmpty, "no slide or fade: \(animated)")
        }

        // MARK: - Standalone button

        private func button(style: PayriffApplePayButtonStyle = PayriffApplePayButtonStyle()) -> (PayriffApplePayButton, Box) {
            let box = Box()
            let button = PayriffApplePayButton(
                orderId: "o1",
                clientSecret: GlobalStateTests.clientSecret,
                style: style,
                onAvailabilityChange: { box.availability.append($0) },
                onResult: { box.results.append($0) }
            )
            return (button, box)
        }

        @MainActor
        final class Box {
            var availability: [Bool] = []
            var results: [PayriffResult] = []
        }

        @Test("PayriffApplePayButton: no size and onAvailabilityChange(false) while Apple Pay is not offered; no order is read without Apple Pay")
        func standaloneNotOffered() async throws {
            let (api, _) = configure(applePay: nil)
            defer { Payriff.reset() }
            let (button, box) = button()
            #expect(button.intrinsicContentSize == .zero)
            button.appear()
            #expect(box.availability == [false])
            #expect(button.intrinsicContentSize == .zero && button.sizeThatFits(CGSize(width: 300, height: 100)) == .zero)
            #expect(button.paymentButton.isHidden)
            #expect(api.requests.isEmpty, "no order is read without Apple Pay")

            // A compromised device: not offered, the order is not read.
            let (deviceAPI, _) = configure()
            Payriff.services.deviceSignals = { [.jailbreakFiles] }
            let (compromised, compromisedBox) = self.button()
            compromised.appear()
            #expect(compromisedBox.availability == [false])
            #expect(deviceAPI.requests.isEmpty)

            // An order that cannot be paid any more: read once, not offered.
            let (orderAPI, _) = configure(order: Bodies.order(status: "APPROVED", methods: ["CARD", "APPLE_PAY"]))
            let (paid, paidBox) = self.button()
            paid.appear()
            try await waitUntil(timeout: 10, "the decision") { !paidBox.availability.isEmpty }
            #expect(paidBox.availability == [false])
            #expect(orderAPI.requests(.order).count == 1)
            #expect(paid.intrinsicContentSize == .zero)
        }

        @Test("Revision 10: the configuration alone offers Apple Pay; a card-only order shows the button in the view and alone")
        func offeredWithoutApplePayMethod() async throws {
            configure(order: Bodies.order(methods: ["CARD"]))
            defer { Payriff.reset() }
            let view = try await loadedView()
            #expect(!view.applePayButton.isHidden && !view.walletDivider.isHidden, "paymentMethods is not checked")
            #expect(view.applePayButton.isEnabled)

            configure(order: Bodies.order(methods: []))
            let (button, box) = button()
            button.appear()
            try await waitUntil(timeout: 10, "the decision") { !box.availability.isEmpty }
            #expect(box.availability == [true])
        }

        @Test("PayriffApplePayButton: shown once offered, 44 high; a tap pays and reports the result; the order is not paid again")
        func standalonePays() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            let (button, box) = button()
            button.appear()
            try await waitUntil(timeout: 10, "the decision") { !box.availability.isEmpty }
            #expect(box.availability == [true])
            #expect(button.intrinsicContentSize == CGSize(width: UIView.noIntrinsicMetric, height: 44))
            #expect(button.sizeThatFits(CGSize(width: 300, height: 100)) == CGSize(width: 300, height: 44))
            button.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
            button.layoutIfNeeded()
            #expect(button.paymentButton.frame == button.bounds && !button.paymentButton.isHidden)
            #expect(button.paymentButton.button.cornerRadius == 16)

            button.paymentButton.tapped()
            #expect(!button.paymentButton.isEnabled)
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            sheet.authorize()
            try await waitUntil(timeout: 10, "the result") { !box.results.isEmpty }
            #expect(box.results == [.success(Self.paid)])
            #expect(!button.paymentButton.isEnabled, "the order is not paid again")
            button.paymentButton.tapped()
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(box.results.count == 1 && api.requests(.pay).count == 1)
            #expect(box.availability == [true], "still shown")
        }

        @Test("PayriffApplePayButton: closing the sheet without paying is cancelled(userClosed) with the order id and status unknown; it can pay again")
        func standaloneClosed() async throws {
            let (api, sheet) = configure()
            defer { Payriff.reset() }
            let (button, box) = button()
            button.appear()
            try await waitUntil(timeout: 10, "the decision") { box.availability == [true] }
            button.paymentButton.tapped()
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            sheet.close()
            try await waitUntil(timeout: 10, "the result") { !box.results.isEmpty }
            #expect(box.results == [.cancelled(PayriffPayment(orderId: "o1", status: .unknown), reason: .userClosed)])
            #expect(button.paymentButton.isEnabled)
            #expect(api.requests(.pay).isEmpty)
            let json = try JSONAny.parse(JSONEncoder().encode(try #require(box.results.first)))
            #expect(json == (try JSONAny.parse(Data(#"{"type":"cancelled","reason":"userClosed","payment":{"orderId":"o1","status":"UNKNOWN","rawStatus":null,"amount":null,"currency":null,"transactionId":null,"originalOrderId":null}}"#.utf8))))
        }

        @Test("PayriffApplePayButton: a new order is decided again; a new style applies at once")
        func standaloneNewOrderAndStyle() async throws {
            let (api, _) = configure()
            defer { Payriff.reset() }
            let (button, box) = button(style: PayriffApplePayButtonStyle(type: .checkout, height: 56))
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            window.addSubview(button)
            window.isHidden = false
            defer { window.isHidden = true }
            try await waitUntil(timeout: 10, "the decision") { box.availability == [true] }
            #expect(button.intrinsicContentSize.height == 56 && button.paymentButton.type == .checkout)
            button.style = PayriffApplePayButtonStyle(type: .donate, theme: .whiteOutline, cornerRadius: 0, height: 10)
            #expect(button.intrinsicContentSize.height == 40 && button.paymentButton.type == .donate && button.paymentButton.theme == .whiteOutline)
            #expect(button.paymentButton.button.cornerRadius == 0)

            button.setOrder(orderId: "o2", clientSecret: GlobalStateTests.clientSecret)
            #expect(box.availability == [true, false], "forgotten until the new order is read")
            try await waitUntil(timeout: 10, "the new decision") { box.availability == [true, false, true] }
            #expect(api.requests(.order).count == 2)
            #expect(api.requests(.order).last?.url?.path.hasSuffix("/o2") == true)
        }

        @Test("PayriffApplePayButtonView passes its order, style and handlers to the button, and has no size while Apple Pay is not offered")
        func swiftUIButton() async throws {
            configure()
            defer { Payriff.reset() }
            var availability: [Bool] = []
            var results: [PayriffResult] = []
            let view = PayriffApplePayButtonView(
                orderId: "o1",
                clientSecret: GlobalStateTests.clientSecret,
                style: PayriffApplePayButtonStyle(type: .buy, height: 50),
                onAvailabilityChange: { availability.append($0) },
                onResult: { results.append($0) }
            )
            let button = PayriffApplePayButton(orderId: "o0", clientSecret: GlobalStateTests.clientSecret)
            view.configure(button)
            #expect(button.orderId == "o1")
            #expect(button.style == PayriffApplePayButtonStyle(type: .buy, height: 50))
            #expect(PayriffApplePayButtonView.fittingSize(of: button, proposedWidth: 320) == .zero)
            button.appear()
            try await waitUntil(timeout: 10, "the decision") { availability == [true] }
            #expect(PayriffApplePayButtonView.fittingSize(of: button, proposedWidth: 320) == CGSize(width: 320, height: 50))
            #expect(PayriffApplePayButtonView.fittingSize(of: button, proposedWidth: nil) == CGSize(width: 320, height: 50))
            #expect(results.isEmpty)
        }
    }
}
#endif
