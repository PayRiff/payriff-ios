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
            pay: RoutedClientAPI.Reply = Bodies.checkStatus,
            status: String = "APPROVED"
        ) -> (api: RoutedClientAPI, sheet: FakeApplePaySheet) {
            Payriff.reset()
            let api = RoutedClientAPI([.order: [order], .pay: [pay], .status: [Bodies.status(status)]])
            let sheet = FakeApplePaySheet()
            Payriff.services.transport = api.transport
            Payriff.services.clock = FakeClock(autoAdvance: false)
            Payriff.services.deviceSignals = { [] }
            Payriff.services.applePay = FakeApplePayPlatform(canPay: canPay, sheet: sheet)
            Payriff.services.appName = { "Example Shop" }
            Payriff.configure(PayriffConfig(publishableKey: GlobalStateTests.publishableKey, environment: .sandbox, applePay: applePay))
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
            #expect(view.applePayButton.button.cornerRadius == 8)
            let original = view.applePayButton.button
            view.style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: 4, height: 48)
            relayout(view)
            #expect(view.applePayButton.button !== original, "PKPaymentButton takes its type and style when it is made")
            #expect(view.applePayButton.type == .buy && view.applePayButton.theme == .black)
            #expect(view.applePayButton.button.superview === view.applePayButton && original.superview == nil)
            #expect(view.applePayButton.button.cornerRadius == 4)
            #expect(view.applePayButton.bounds.height == 48)
            view.style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: -2, height: 30)
            relayout(view)
            #expect(view.applePayButton.button.cornerRadius == 0)
            #expect(view.applePayButton.bounds.height == 40)
            view.style.buttonHeight = 20
            view.style.applePayButton = PayriffApplePayButtonStyle()
            relayout(view)
            #expect(view.applePayButton.bounds.height == 40, "also the view's own height")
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
